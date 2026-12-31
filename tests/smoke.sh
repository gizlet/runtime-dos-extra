#!/bin/sh
# Runs inside the Bazel build VM (libkrun on Apple Silicon macOS, Linux
# namespaces on ARM64 Linux):
#   1. Unpacks runtime.sqfs and asserts zero duplicate system libraries & symlinks
#   2. Assembles a Runtime 1 fixture from pinned forky (20261208T000000Z) .debs
#   3. Verifies dynamic linking of RetroArch and all 8 cores against Runtime 1
#   4. Verifies all 8 *_libretro.so cores dlopen(RTLD_NOW) via Runtime 1 loader
#      and export retro_api_version + retro_get_system_info under QEMU Cortex-A35
#   5. Runs QEMU Cortex-A35 120-frame DOSBox Pure smoke test on synthetic demo.dosz
#   6. Runs bin/launch run --dir --entry --save -- --core ... end-to-end
#      (GIZLET_RUNNER_ROOT, read-only --dir, isolated --save, gizlet input
#      resolve --sh, PipeWire env + ro bind mount, SIGTERM cleanup, UID 20001)
set -eu

sqfs=$1
launch_bin=$2
core_probe=$3
alsa_plugin=$4
make_test_dos=$5

work=$(mktemp -d "${TEST_TMPDIR:-/tmp}/dos-extra-smoke.XXXXXX")
noatime_mnt=""
created_pw_dir=0
cleanup() {
    if [ "$created_pw_dir" -eq 1 ]; then
        rm -rf /run/pipewire 2>/dev/null || true
    fi
    if [ -n "$noatime_mnt" ]; then
        umount "$noatime_mnt" 2>/dev/null || true
    fi
    rm -rf "$work"
}
trap cleanup EXIT

step() { printf '==> %s\n' "$*"; }
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }

step "Unpack runtime.sqfs and assert zero duplicate system libraries"
rootfs=$work/rootfs
unsquashfs -q -no-xattrs -d "$rootfs" "$sqfs"

[ -d "$rootfs/lib" ] && [ ! -L "$rootfs/lib" ] || fail "/lib must be a real directory"
[ -x "$rootfs/bin/launch" ] || fail "missing bin/launch in runtime.sqfs"
readelf -h "$rootfs/bin/launch" | grep -q 'Machine:.*AArch64' || fail "bin/launch not AArch64"
if readelf -l "$rootfs/bin/launch" | grep -q 'INTERP'; then
    fail "bin/launch must be static"
fi

forbidden=$(find "$rootfs" \( \( -type f -o -type l \) \( \
    -name 'libfreetype.so*' -o -name 'libpng16.so*' -o \
    -name 'libc.so*' -o -name 'ld-linux-aarch64.so*' -o \
    -name 'libm.so*' -o -name 'libmvec.so*' -o -name 'libpthread.so*' -o \
    -name 'libdl.so*' -o -name 'librt.so*' -o -name 'libresolv.so*' -o \
    -name 'libutil.so*' -o -name 'libanl.so*' -o -name 'libBrokenLocale.so*' -o \
    -name 'libnss_*.so*' -o -name 'libnsl*.so*' -o -name 'libthread_db*.so*' -o \
    -name 'libstdc++*' -o -name 'libgcc_s*' -o \
    -name 'libEGL*' -o -name 'libGLES*' -o -name 'libGLX*' -o \
    -name 'libOpenGL*' -o -name 'libGLdispatch*' -o -name 'libglvnd*' -o \
    -name 'libgbm*' -o -name 'libdrm*' -o -name 'libgallium*' -o \
    -name 'libglapi*' -o -name 'libLLVM*' -o \
    -name 'libasound*' -o -name 'libpipewire*' -o -name 'libspa*' -o \
    -name 'libSDL2*' -o -name 'libSDL3*' -o -name 'libSDL*' -o \
    -name 'libudev*' -o -name 'libz.so*' -o -name 'libzstd*' -o -name 'libFLAC*' -o \
    -name 'libogg.so*' -o -name 'libvorbis.so*' -o -name 'libvorbisenc.so*' -o \
    -name 'libmpg123*' -o -name 'libmp3lame*' -o -name 'libopus.so*' -o \
    -name 'libbz2.so*' -o -name 'libbrotli*' \
\) \) -o -type d -name 'dri' -o -type d -name 'gconv' -o -type d -name 'alsa-lib' -o -path '*/share/alsa' -o -path '*/share/pipewire')
[ -z "$forbidden" ] || fail "forbidden duplicate system libraries in runtime.sqfs: $forbidden"

absolute=$(find "$rootfs" -type l -lname '/*')
[ -z "$absolute" ] || fail "absolute symlinks in runtime.sqfs: $absolute"

[ -s "$rootfs/usr/share/doc/retroarch-assets/copyright" ] || fail "missing retroarch-assets copyright"
for font_bin in \
    bitmap10x10_eng.bin bitmap10x10_chn.bin bitmap10x10_jpn.bin \
    bitmap10x10_kor.bin bitmap10x10_rus.bin bitmap6x10_eng.bin bitmap6x10_lse.bin; do
    f="$rootfs/usr/share/libretro/assets/rgui/font/$font_bin"
    [ -s "$f" ] || fail "missing RGUI bitmap font $font_bin"
    magic=$(head -c 6 "$f")
    [ "$magic" = "#RZIPv" ] || fail "unexpected RGUI font header in $font_bin: $magic"
done
for font_txt in bitmap10x10_chn.txt bitmap10x10_jpn.txt bitmap10x10_kor.txt; do
    [ -s "$rootfs/usr/share/libretro/assets/rgui/font/$font_txt" ] || fail "missing RGUI font notice $font_txt"
done
grep -Fxq 'assets_directory = "/usr/share/libretro/assets"' "$rootfs/usr/share/gizlet-retroarch/gizlet.cfg" || \
    fail "gizlet.cfg missing assets_directory"
for cfg_line in \
    'netplay_public_announce = "false"' \
    'netplay_nat_traversal = "false"' \
    'netplay_use_mitm_server = "false"' \
    'cheevos_enable = "false"'; do
    grep -Fxq "$cfg_line" "$rootfs/usr/share/gizlet-retroarch/gizlet.cfg" || \
        fail "gizlet.cfg missing $cfg_line"
done
grep -Fxq 'menu_show_advanced_settings = "true"' "$rootfs/usr/share/gizlet-retroarch/defaults.cfg" || \
    fail "defaults.cfg missing menu_show_advanced_settings = true"

step "Assemble Runtime 1 fixture and extract qemu-aarch64 from forky debs"
rt1_unpack=$work/rt1_unpack
rt1=$work/rt1
qemu_unpack=$work/qemu
mkdir -p "$rt1_unpack" "$rt1/lib" "$rt1/share" "$qemu_unpack"

for deb in $(find /in -name '*.deb' | sort); do
    case "${deb##*/}" in
        qemu-user.deb|qemu-user_*.deb)
            dpkg-deb -x "$deb" "$qemu_unpack"
            ;;
        *)
            dpkg-deb -x "$deb" "$rt1_unpack"
            ;;
    esac
done

for d in "$rt1_unpack/usr/lib/aarch64-linux-gnu" "$rt1_unpack/lib/aarch64-linux-gnu"; do
    [ -d "$d" ] && cp -a "$d/." "$rt1/lib/"
done
if [ ! -e "$rt1/lib/ld-linux-aarch64.so.1" ]; then
    for cand in "$rt1_unpack/lib/ld-linux-aarch64.so.1" "$rt1_unpack/usr/lib/ld-linux-aarch64.so.1" "$rt1/lib/ld-linux-aarch64.so.1"; do
        [ -e "$cand" ] && cp -a "$cand" "$rt1/lib/ld-linux-aarch64.so.1" && break
    done
fi
[ -f "$rt1/lib/ld-linux-aarch64.so.1" ] || fail "Runtime 1 fixture lacks ld-linux-aarch64.so.1"
[ -d "$rt1_unpack/usr/share/alsa" ] && cp -a "$rt1_unpack/usr/share/alsa" "$rt1/share/alsa"

qemu_bin="$qemu_unpack/usr/bin/qemu-aarch64"
[ -x "$qemu_bin" ] || fail "missing qemu-aarch64 from qemu-user deb"
cpu="$qemu_bin -cpu cortex-a35"

step "Verify dynamic linking of RetroArch and all 8 cores against Runtime 1"
lib_path="$rt1/lib:$rootfs/usr/lib/aarch64-linux-gnu"
ld_so="$rt1/lib/ld-linux-aarch64.so.1"
cores_dir="$rootfs/usr/lib/aarch64-linux-gnu/libretro"

ALL_CORES="
dosbox_pure
easyrpg
tyrquake
ecwolf
nxengine
cannonball
dinothawr
xrick
"

for name in $ALL_CORES; do
    so="$cores_dir/${name}_libretro.so"
    info="$rootfs/usr/share/libretro/info/${name}_libretro.info"
    [ -f "$so" ] || fail "missing core $so"
    [ -f "$info" ] || fail "missing core info $info"
done

for elf in "$rootfs/usr/bin/retroarch" "$cores_dir"/*_libretro.so; do
    [ -e "$elf" ] || fail "missing ELF $elf"
    out=$("$ld_so" --library-path "$lib_path" --list "$elf" 2>&1) || {
        echo "$out" >&2
        fail "ld.so --list failed for $elf"
    }
    if printf '%s\n' "$out" | grep -q 'not found'; then
        echo "$out" >&2
        fail "unresolved library in $elf"
    fi
done

ra_ldd=$("$ld_so" --library-path "$lib_path" --list "$rootfs/usr/bin/retroarch")
for shared_rt1 in libc.so.6 libm.so.6 libasound.so.2 libdrm.so.2 libgbm.so.1 libEGL.so.1 libGLESv2.so.2 libudev.so.1 libfreetype.so.6 libpng16.so.16; do
    printf '%s\n' "$ra_ldd" | grep -Fq "$shared_rt1 => $rt1/lib/" || {
        echo "$ra_ldd" >&2
        fail "RetroArch did not resolve $shared_rt1 from Runtime 1 ($rt1/lib)"
    }
done

step "Verify all 8 *_libretro.so cores dlopen(RTLD_NOW) and export retro_get_system_info via Runtime 1"
probe_args=""
for name in $ALL_CORES; do
    probe_args="$probe_args $cores_dir/${name}_libretro.so"
done
# shellcheck disable=SC2086
$cpu "$ld_so" --library-path "$lib_path" "$core_probe" $probe_args

step "QEMU Cortex-A35 smoke tests: bin/launch + RetroArch + DOSBox Pure (120 frames)"
$cpu "$launch_bin" --version | grep -q 'io\.gizlet\.runtime-dos-extra' || fail "launch --version failed under QEMU"
$cpu "$launch_bin" --help 2>&1 | grep -q 'usage: launch run' || fail "launch --help failed under QEMU"

ra_run="$cpu $ld_so --library-path $lib_path $rootfs/usr/bin/retroarch"
$ra_run --version 2>&1 | grep -q '1\.22\.2' || { $ra_run --version; fail "unexpected retroarch version"; }
$ra_run --features > "$work/features.txt" 2>&1
for feature in KMS EGL OpenGLES UDEV ALSA FreeType Netplay; do
    grep -Eq "^[[:space:]]*$feature[[:space:]]+-.*: yes$" "$work/features.txt" || {
        cat "$work/features.txt" >&2
        fail "RetroArch lacks $feature"
    }
done
grep -Eq '^[[:space:]]*Network Command[[:space:]]+-.*: yes$' "$work/features.txt" || {
    cat "$work/features.txt" >&2
    fail "RetroArch lacks Network Command"
}
if grep -Eq '^[[:space:]]*SSL[[:space:]]+-.*: yes$' "$work/features.txt"; then
    cat "$work/features.txt" >&2
    fail "RetroArch unexpectedly enabled SSL"
fi
grep -aFq 'READ_CORE_RAM' "$rootfs/usr/bin/retroarch" || \
    fail "RetroArch lacks READ_CORE_RAM"

payloads=$work/payloads
python3 -I "$make_test_dos" "$payloads"

cat > "$work/smoke.cfg" <<EOF
video_driver = "null"
audio_driver = "null"
input_driver = "null"
input_joypad_driver = "null"
libretro_info_path = "$rootfs/usr/share/libretro/info"
savefile_directory = "$work/qemu-save"
savestate_directory = "$work/qemu-save"
system_directory = "$work/qemu-save"
config_save_on_exit = "false"
EOF
mkdir -p "$work/qemu-save" "$work/qemu-home"

if ! HOME="$work/qemu-home" $ra_run --config "$work/smoke.cfg" --max-frames=120 \
    --verbose -L "$cores_dir/dosbox_pure_libretro.so" "$payloads/demo.dosz" > "$work/qemu-dosbox.log" 2>&1; then
    cat "$work/qemu-dosbox.log" >&2
    fail "dosbox_pure failed on demo.dosz under QEMU Cortex-A35"
fi
grep -q '\[Core\] Geometry:' "$work/qemu-dosbox.log" && grep -q 'Content ran for' "$work/qemu-dosbox.log" || {
    cat "$work/qemu-dosbox.log" >&2
    fail "dosbox_pure did not run 120 frames on demo.dosz"
}
echo "QEMU Cortex-A35 ok: dosbox_pure -> demo.dosz (120 frames)"

step "End-to-end bin/launch run --dir --entry --save -- --core (namespace + save isolation + gizlet input)"
content=$work/content
save=$work/save
mock_bin=$work/mock-bin
mkdir -p "$content/dos" "$save" "$mock_bin"
cp "$payloads/demo.dosz" "$content/dos/demo.dosz"
chmod 0755 "$work"
chmod -R a+rX "$rt1" "$rootfs" "$content" "$mock_bin"
chmod -R a-w "$content"

cat > "$mock_bin/gizlet" <<'EOF'
#!/bin/sh
if [ "$*" = "input resolve --sh" ]; then
    cat <<'SH'
GIZLET_INPUT_VERSION=1
GIZLET_INPUT_FROM_FILE=0
GIZLET_SWAP_AB_RESOLVED=1
GIZLET_GAMEPAD_A=south
GIZLET_GAMEPAD_B=east
GIZLET_GAMEPAD_X=north
GIZLET_GAMEPAD_Y=west
GIZLET_GAMEPAD_L1=left_shoulder
GIZLET_GAMEPAD_R1=right_shoulder
GIZLET_GAMEPAD_L2=left_trigger
GIZLET_GAMEPAD_R2=right_trigger
GIZLET_GAMEPAD_SELECT=back
GIZLET_GAMEPAD_START=start
GIZLET_GAMEPAD_L3=left_stick
GIZLET_GAMEPAD_R3=right_stick
GIZLET_GAMEPAD_UP=dpad_up
GIZLET_GAMEPAD_DOWN=dpad_down
GIZLET_GAMEPAD_LEFT=dpad_left
GIZLET_GAMEPAD_RIGHT=dpad_right
GIZLET_KEYBOARD_UP=ArrowUp
GIZLET_KEYBOARD_DOWN=ArrowDown
GIZLET_KEYBOARD_LEFT=ArrowLeft
GIZLET_KEYBOARD_RIGHT=ArrowRight
GIZLET_KEYBOARD_A=Space
GIZLET_KEYBOARD_B=Backspace
GIZLET_KEYBOARD_X=KeyI
GIZLET_KEYBOARD_Y=KeyU
GIZLET_KEYBOARD_L1=KeyQ
GIZLET_KEYBOARD_R1=KeyE
GIZLET_KEYBOARD_L2=KeyZ
GIZLET_KEYBOARD_R2=KeyC
GIZLET_KEYBOARD_SELECT=KeyO
GIZLET_KEYBOARD_START=KeyP
GIZLET_DEADZONE_LEFT=0.25
GIZLET_DEADZONE_RIGHT=0.18
SH
    exit 0
fi
exit 2
EOF
chmod 0755 "$mock_bin/gizlet"

cat > "$save/headless.cfg" <<'EOF'
video_driver = "null"
audio_driver = "null"
input_driver = "null"
input_joypad_driver = "null"
EOF

PATH="$mock_bin:$PATH" \
    GIZLET_RUNTIME_1="$rt1" \
    GIZLET_RUNNER_ROOT="$rootfs" \
    GIZLET_APP_ID="io.test.dos" \
    GIZLET_LANG="zh-CN" \
    "$launch_bin" run \
        --dir="$content" \
        --entry="dos/demo.dosz" \
        --save="$save" \
        -- --core dosbox_pure --max-frames=120 --verbose --appendconfig /save/headless.cfg \
        > "$work/e2e.log" 2>&1 || {
    cat "$work/e2e.log" >&2
    [ -f "$save/logs/retroarch.log" ] && cat "$save/logs/retroarch.log" >&2
    fail "bin/launch run failed"
}

[ -f "$save/retroarch.cfg" ] || fail "missing /save/retroarch.cfg"
[ -d "$save/saves" ] && [ -d "$save/states" ] && [ -d "$save/screenshots" ] || fail "missing save subdirs"
[ -f "$save/logs/retroarch.log" ] || fail "missing /save/logs/retroarch.log"
grep -q '\[Core\] Geometry:' "$save/logs/retroarch.log" || {
    cat "$save/logs/retroarch.log" >&2
    fail "E2E log missing Core Geometry"
}
grep -q 'Content ran for' "$save/logs/retroarch.log" || {
    cat "$save/logs/retroarch.log" >&2
    fail "E2E log missing Content ran for"
}
grep -Fq 'Appending config: "/usr/share/gizlet-retroarch/gizlet.cfg"' "$save/logs/retroarch.log" || {
    cat "$save/logs/retroarch.log" >&2
    fail "E2E did not load gizlet.cfg"
}
grep -Fq 'Appending config: "/run/retroarch/launch.cfg"' "$save/logs/retroarch.log" || {
    cat "$save/logs/retroarch.log" >&2
    fail "E2E did not load launch.cfg"
}
grep -Fq 'Appending config: "/save/headless.cfg"' "$save/logs/retroarch.log" || {
    cat "$save/logs/retroarch.log" >&2
    fail "E2E did not load headless.cfg"
}
! grep -Fq 'Failed to append config' "$save/logs/retroarch.log" || fail "Failed to append config in E2E log"
! grep -Eiq 'missing.*rgui|rgui.*missing|缺少.*rgui' "$save/logs/retroarch.log" || {
    cat "$save/logs/retroarch.log" >&2
    fail "E2E reported missing RGUI fonts"
}
grep -Fxq 'assets_directory = "/usr/share/libretro/assets"' "$save/retroarch.cfg" || {
    grep -E 'assets_directory|user_language' "$save/retroarch.cfg" >&2 || true
    fail "E2E did not persist assets_directory"
}
grep -Fxq 'user_language = "12"' "$save/retroarch.cfg" || {
    grep -E 'assets_directory|user_language' "$save/retroarch.cfg" >&2 || true
    fail "E2E did not persist user_language = 12"
}
[ "$(find "$content" -type f | wc -l)" -eq 1 ] || fail "content dir was mutated!"

step "Verify SIGTERM forwarding and child cleanup in bin/launch"
probe_root=$work/probe_root
cp -a "$rootfs" "$probe_root"
mkdir -p "$probe_root/bin" "$probe_root/usr/bin"
cp -L /bin/busybox "$probe_root/bin/busybox"
chmod 0755 "$probe_root/bin/busybox"
ln -sf busybox "$probe_root/bin/sh"
ln -sf busybox "$probe_root/bin/sleep"
ln -sf busybox "$probe_root/bin/touch"
ln -sf busybox "$probe_root/bin/grep"
cat > "$probe_root/usr/bin/retroarch" <<'EOF'
#!/bin/sh
/bin/sleep 67 &
/bin/touch /save/probe_ready
wait
EOF
chmod 0755 "$probe_root/usr/bin/retroarch"

probe_save=$work/probe_save
mkdir -p "$probe_save"
GIZLET_RUNTIME_1="$rt1" \
    GIZLET_RUNNER_ROOT="$probe_root" \
    "$launch_bin" run --dir="$content" --entry="dos/demo.dosz" --save="$probe_save" -- --core dosbox_pure \
    > "$work/sig.log" 2>&1 &
lpid=$!

tries=0
while [ ! -f "$probe_save/probe_ready" ]; do
    kill -0 "$lpid" 2>/dev/null || { cat "$work/sig.log" >&2; fail "launch exited before probe_ready"; }
    [ "$tries" -lt 100 ] || fail "timed out waiting for probe_ready"
    sleep 0.1
    tries=$((tries + 1))
done

kill -TERM "$lpid"
status=0
wait "$lpid" || status=$?
[ "$status" -eq 143 ] || fail "expected exit 143 on SIGTERM, got $status"

sleep 0.1
for cmd in /proc/[0-9]*/cmdline; do
    [ -r "$cmd" ] || continue
    if tr '\0' ' ' < "$cmd" 2>/dev/null | grep -Fq '/bin/sleep 67'; then
        fail "orphan child /bin/sleep 67 survived SIGTERM cleanup"
    fi
done

step "Verify privilege drop, ALSA plugin resolution via Runtime 1, and PipeWire env/mount"
cp "$core_probe" "$probe_root/usr/bin/core_probe"
chmod 0755 "$probe_root/usr/bin/core_probe"
chmod -R a+rX "$probe_root"

alsa_rt1=$work/alsa_rt1
cp -a "$rt1" "$alsa_rt1"
mkdir -p "$alsa_rt1/lib/alsa-lib"
cp "$alsa_plugin" "$alsa_rt1/lib/alsa-lib/libasound_module_pcm_testpw.so"
printf '\npcm.!default {\n    type testpw\n}\n' >> "$alsa_rt1/share/alsa/alsa.conf"
chmod -R a+rX "$alsa_rt1"

cat > "$probe_root/usr/bin/retroarch" <<'EOF'
#!/bin/sh
set -eu
grep -E '^(Uid|Gid|NoNewPrivs|CapInh|CapPrm|CapEff|CapBnd|CapAmb):' /proc/self/status > /save/priv_probe.txt
{
    printf 'ALSA_CONFIG_DIR=%s\n' "${ALSA_CONFIG_DIR:-}"
    printf 'ALSA_CONFIG_PATH=%s\n' "${ALSA_CONFIG_PATH:-}"
    printf 'ALSA_PLUGIN_DIR=%s\n' "${ALSA_PLUGIN_DIR:-}"
    printf 'PIPEWIRE_RUNTIME_DIR=%s\n' "${PIPEWIRE_RUNTIME_DIR:-}"
    printf 'PIPEWIRE_CONFIG_DIR=%s\n' "${PIPEWIRE_CONFIG_DIR:-}"
    printf 'PIPEWIRE_MODULE_DIR=%s\n' "${PIPEWIRE_MODULE_DIR:-}"
    printf 'SPA_PLUGIN_DIR=%s\n' "${SPA_PLUGIN_DIR:-}"
    /bin/grep -E '^(user_language|video_font_path) =' /run/retroarch/launch.cfg || true
    if [ -d /run/pipewire ]; then
        printf 'PW_DIR=1\n'
        [ -f /run/pipewire/probe-marker ] && printf 'PW_MARKER=1\n' || printf 'PW_MARKER=0\n'
        if ( : > /run/pipewire/write-test ) 2>/dev/null; then
            printf 'PW_WRITABLE=1\n'
        else
            printf 'PW_WRITABLE=0\n'
        fi
        while read -r _ _ _ _ mp opts _rest; do
            if [ "$mp" = "/run/pipewire" ]; then
                printf 'PW_OPTS=%s\n' "$opts"
            fi
        done < /proc/self/mountinfo
    else
        printf 'PW_DIR=0\n'
    fi
} > /save/pw_probe.txt
[ ! -e /usr/lib/aarch64-linux-gnu/alsa-lib ] || { echo "unexpected container alsa-lib dir" >&2; exit 1; }
/usr/bin/core_probe --alsa-default > /save/alsa_probe.out 2>&1
EOF
chmod 0755 "$probe_root/usr/bin/retroarch"

pw_save_absent=$work/pw_save_absent
mkdir -p "$pw_save_absent" "$alsa_rt1/share/fonts"
printf 'placeholder-ttf\n' > "$alsa_rt1/share/fonts/GizletSans-Regular.ttf"
chmod 0644 "$alsa_rt1/share/fonts/GizletSans-Regular.ttf"
GIZLET_RUNTIME_1="$alsa_rt1" \
    GIZLET_RUNNER_ROOT="$probe_root" \
    GIZLET_LANG="zh-CN" \
    "$launch_bin" run --dir="$content" --entry="dos/demo.dosz" --save="$pw_save_absent" -- --core dosbox_pure || {
    [ -f "$pw_save_absent/alsa_probe.out" ] && cat "$pw_save_absent/alsa_probe.out" >&2
    fail "privilege/ALSA/PipeWire probe failed"
}
rm -rf "$alsa_rt1/share/fonts"
grep -Fxq 'user_language = "12"' "$pw_save_absent/pw_probe.txt" || fail "missing user_language = 12 in launch.cfg"
grep -Fxq 'video_font_path = "/data/device/runtime/1/share/fonts/GizletSans-Regular.ttf"' "$pw_save_absent/pw_probe.txt" || fail "missing video_font_path in launch.cfg"
grep -Fxq 'ALSA_PLUGIN_DIR=/data/device/runtime/1/lib/alsa-lib' "$pw_save_absent/pw_probe.txt" || fail "missing ALSA_PLUGIN_DIR"
grep -Fxq 'opened_from_rt1_alsa_plugin' "$pw_save_absent/alsa_plugin_marker.txt" || fail "ALSA default did not load Runtime 1 plugin"
grep -Fxq 'OK alsa default opened' "$pw_save_absent/alsa_probe.out" || fail "core_probe --alsa-default did not succeed"
grep -Eq '^NoNewPrivs:[[:space:]]+1$' "$pw_save_absent/priv_probe.txt" || { cat "$pw_save_absent/priv_probe.txt" >&2; fail "NoNewPrivs not set"; }
for cap_field in CapInh CapPrm CapEff CapBnd CapAmb; do
    grep -Eq "^${cap_field}:[[:space:]]+0000000000000000$" "$pw_save_absent/priv_probe.txt" || {
        cat "$pw_save_absent/priv_probe.txt" >&2
        fail "$cap_field was not cleared"
    }
done
uid_map=$(awk '{print $1, $2, $3}' /proc/self/uid_map 2>/dev/null || echo "")
if [ "$(id -u)" -eq 0 ] && [ "$uid_map" = "0 0 4294967295" ]; then
    grep -Eq '^Uid:[[:space:]]+20001[[:space:]]+20001[[:space:]]+20001[[:space:]]+20001$' "$pw_save_absent/priv_probe.txt" || {
        cat "$pw_save_absent/priv_probe.txt" >&2
        fail "root path did not drop UID 0 to 20001"
    }
    grep -Eq '^Gid:[[:space:]]+20001[[:space:]]+20001[[:space:]]+20001[[:space:]]+20001$' "$pw_save_absent/priv_probe.txt" || {
        cat "$pw_save_absent/priv_probe.txt" >&2
        fail "root path did not drop GID 0 to 20001"
    }
fi
grep -Fxq 'PIPEWIRE_RUNTIME_DIR=/run/pipewire' "$pw_save_absent/pw_probe.txt" || fail "missing PIPEWIRE_RUNTIME_DIR"
grep -Fxq 'PIPEWIRE_CONFIG_DIR=/data/device/runtime/1/share/pipewire' "$pw_save_absent/pw_probe.txt" || fail "missing PIPEWIRE_CONFIG_DIR"
grep -Fxq 'PIPEWIRE_MODULE_DIR=/data/device/runtime/1/lib/pipewire-0.3' "$pw_save_absent/pw_probe.txt" || fail "missing PIPEWIRE_MODULE_DIR"
grep -Fxq 'SPA_PLUGIN_DIR=/data/device/runtime/1/lib/spa-0.2' "$pw_save_absent/pw_probe.txt" || fail "missing SPA_PLUGIN_DIR"
if [ ! -e /run/pipewire ]; then
    grep -Fxq 'PW_DIR=0' "$pw_save_absent/pw_probe.txt" || fail "expected /run/pipewire absent when host lacks it"

    if mkdir -p /run/pipewire 2>/dev/null; then
        created_pw_dir=1
        printf 'ok\n' > /run/pipewire/probe-marker
        pw_save_present=$work/pw_save_present
        mkdir -p "$pw_save_present"
        GIZLET_RUNTIME_1="$alsa_rt1" \
            GIZLET_RUNNER_ROOT="$probe_root" \
            "$launch_bin" run --dir="$content" --entry="dos/demo.dosz" --save="$pw_save_present" -- --core dosbox_pure
        grep -Fxq 'PW_DIR=1' "$pw_save_present/pw_probe.txt" || fail "expected /run/pipewire mounted when host has it"
        grep -Fxq 'PW_MARKER=1' "$pw_save_present/pw_probe.txt" || fail "host /run/pipewire marker missing in container"
        grep -Fxq 'PW_WRITABLE=0' "$pw_save_present/pw_probe.txt" || fail "/run/pipewire unexpectedly writable in container"
        pw_opts=$(awk -F= '$1 == "PW_OPTS" { print $2 }' "$pw_save_present/pw_probe.txt" | tail -n 1)
        for flag in ro nosuid nodev noexec; do
            case ",$pw_opts," in
                *",$flag,"*) ;;
                *) fail "/run/pipewire mount missing $flag (got: $pw_opts)" ;;
            esac
        done
        rm -rf /run/pipewire
        created_pw_dir=0
    fi
fi

step "Verify unprivileged execution (UID 20001, NoNewPrivs=1, unwritable HOME, noatime mount)"
chmod 0755 "$work"
chmod -R a+rX "$rt1" "$rootfs" "$content" "$mock_bin"
unpriv_launch=$work/launch-unpriv
cp "$launch_bin" "$unpriv_launch"
chmod 0755 "$unpriv_launch"
unpriv_save=$work/unpriv-save
mkdir -p "$unpriv_save"
cat > "$unpriv_save/headless.cfg" <<'EOF'
video_driver = "null"
audio_driver = "null"
input_driver = "null"
input_joypad_driver = "null"
EOF

noatime_dir=$work/noatime-content
mkdir -p "$noatime_dir"
if mount -t tmpfs -o mode=0755,noatime,nodiratime tmpfs "$noatime_dir" 2>/dev/null; then
    noatime_mnt=$noatime_dir
    mkdir -p "$noatime_dir/dos"
    cp "$payloads/demo.dosz" "$noatime_dir/dos/demo.dosz"
    chmod -R a+rX,a-w "$noatime_dir"
    unpriv_content=$noatime_dir
else
    unpriv_content=$content
fi

python3 - "$mock_bin:$PATH" "$rt1" "$rootfs" "$unpriv_launch" "$unpriv_content" "$unpriv_save" "$work/unpriv.log" <<'PY'
import ctypes, os, pathlib, subprocess, sys

path_env, rt1, rootfs, launch_bin, content_dir, save_dir, log_path = sys.argv[1:]
uid_map = pathlib.Path("/proc/self/uid_map").read_text(encoding="utf-8").split()
in_initial_userns = (os.geteuid() == 0 and uid_map == ["0", "0", "4294967295"])
drop_uid = 20001 if in_initial_userns else None

if drop_uid is not None:
    os.chown(save_dir, drop_uid, drop_uid)
    os.chmod(save_dir, 0o700)
    hcfg = os.path.join(save_dir, "headless.cfg")
    os.chown(hcfg, drop_uid, drop_uid)

libc = ctypes.CDLL("libc.so.6", use_errno=True)
PR_SET_NO_NEW_PRIVS = 38

def preexec():
    if drop_uid is not None:
        os.setgid(drop_uid)
        os.setuid(drop_uid)
    os.umask(0o007)
    if libc.prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0) != 0:
        err = ctypes.get_errno()
        raise OSError(err, os.strerror(err))

env = {
    "PATH": path_env,
    "HOME": "/nonexistent-host-home",
    "TMPDIR": "/nonexistent-host-tmpdir",
    "GIZLET_RUNTIME_1": rt1,
    "GIZLET_RUNNER_ROOT": rootfs,
    "GIZLET_APP_ID": "io.test.dos.unpriv",
}
with open(log_path, "wb") as lf:
    res = subprocess.run(
        [
            launch_bin, "run",
            f"--dir={content_dir}",
            "--entry=dos/demo.dosz",
            f"--save={save_dir}",
            "--", "--core", "dosbox_pure", "--max-frames=120", "--verbose",
            "--appendconfig", "/save/headless.cfg",
        ],
        env=env,
        stdout=lf,
        stderr=subprocess.STDOUT,
        preexec_fn=preexec,
    )
if res.returncode != 0:
    sys.stderr.write(pathlib.Path(log_path).read_text(errors="replace"))
    raise SystemExit(f"unprivileged bin/launch failed with {res.returncode}")

ra_log = pathlib.Path(save_dir) / "logs" / "retroarch.log"
assert ra_log.is_file(), "missing unprivileged retroarch.log"
text = ra_log.read_text(errors="replace")
assert "Content ran for" in text, f"unprivileged run did not complete 120 frames:\n{text}"
if drop_uid is not None:
    assert os.stat(ra_log).st_uid == drop_uid, f"expected uid {drop_uid}, got {os.stat(ra_log).st_uid}"
mode = f"UID={drop_uid}" if drop_uid is not None else "userns-mapped"
print(f"unprivileged RetroArch smoke ok ({mode}, NoNewPrivs=1, unwritable HOME/TMPDIR)")
PY

echo "smoke.sh: all checks passed"
