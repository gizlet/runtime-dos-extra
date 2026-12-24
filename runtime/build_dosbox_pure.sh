#!/bin/sh
set -eu

out=$1
sysroot=/tmp/forky
. /in/build_sysroot.sh
trap 'teardown_forky_sysroot "$sysroot"' EXIT
setup_forky_sysroot "$sysroot" /in/debs

chroot "$sysroot" /usr/bin/env -i \
    PATH=/usr/sbin:/usr/bin:/sbin:/bin \
    HOME=/tmp \
    LC_ALL=C \
    TZ=UTC \
    SOURCE_DATE_EPOCH="$SOURCE_DATE_EPOCH" \
    /bin/sh -eu -c '
        tarball=$(echo /in/source/dosbox-pure-*.tar.gz)
        [ -f "$tarball" ] || { echo "missing dosbox-pure tarball" >&2; exit 1; }
        mkdir -p /tmp/src
        tar --strip-components=1 -xzf "$tarball" -C /tmp/src
        cd /tmp/src

        jobs=$(nproc 2>/dev/null || echo 4)
        make -j"$jobs" platform=unix > /tmp/make.log 2>&1 || {
            tail -80 /tmp/make.log >&2
            exit 1
        }
        [ -f dosbox_pure_libretro.so ] || { echo "missing dosbox_pure_libretro.so" >&2; exit 1; }
        strip --strip-unneeded dosbox_pure_libretro.so

        readelf -h dosbox_pure_libretro.so | grep -q "Machine:.*AArch64"
        nm -D --defined-only dosbox_pure_libretro.so | grep -q " retro_get_system_info$" || {
            echo "dosbox_pure_libretro.so does not export retro_get_system_info" >&2
            exit 1
        }
        needed=$(readelf -dW dosbox_pure_libretro.so | sed -n "s/.*(NEEDED).*\[\(.*\)\]/\1/p" | tr "\n" " ")
        echo "dosbox_pure DT_NEEDED: $needed"
        for bad in libX11 libwayland libQt libavcodec libpulse libvulkan libSDL; do
            case "$needed" in
                *"$bad"*) echo "unexpected DT_NEEDED $bad in dosbox_pure" >&2; exit 1 ;;
            esac
        done

        mkdir -p /tmp/stage/usr/lib/aarch64-linux-gnu/libretro \
                 /tmp/stage/usr/share/doc/libretro-dosbox-pure
        install -m 0644 dosbox_pure_libretro.so /tmp/stage/usr/lib/aarch64-linux-gnu/libretro/dosbox_pure_libretro.so
        {
            echo "Upstream-Name: DOSBox Pure"
            echo "Source: https://github.com/schellingb/dosbox-pure"
            echo "License: GPL-2.0-or-later"
            echo ""
            cat LICENSE
        } > /tmp/stage/usr/share/doc/libretro-dosbox-pure/copyright
    '

mkdir -p "$(dirname "/out/$out")"
tar --sort=name --owner=0 --group=0 --numeric-owner \
    --mtime="@$SOURCE_DATE_EPOCH" -I 'gzip -n' -cf "/out/$out" -C "$sysroot/tmp/stage" usr
