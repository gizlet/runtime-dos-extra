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
        player_tar=$(echo /in/source/easyrpg-player-*.tar.gz)
        liblcf_tar=$(echo /in/source/easyrpg-liblcf-*.tar.gz)
        common_tar=$(echo /in/source/libretro-common-*.tar.gz)
        [ -f "$player_tar" ] && [ -f "$liblcf_tar" ] && [ -f "$common_tar" ] || {
            echo "missing EasyRPG source tarballs in /in/source" >&2
            exit 1
        }

        mkdir -p /tmp/src /tmp/src/lib/liblcf /tmp/src/builds/libretro/libretro-common
        tar --strip-components=1 -xzf "$player_tar" -C /tmp/src
        tar --strip-components=1 -xzf "$liblcf_tar" -C /tmp/src/lib/liblcf
        tar --strip-components=1 -xzf "$common_tar" -C /tmp/src/builds/libretro/libretro-common

        jobs=$(nproc 2>/dev/null || echo 4)
        cmake -S /tmp/src -B /tmp/build -G Ninja \
            -DCMAKE_BUILD_TYPE=Release \
            -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
            -DCMAKE_C_FLAGS="-ffile-prefix-map=/tmp/src/=" \
            -DCMAKE_CXX_FLAGS="-ffile-prefix-map=/tmp/src/=" \
            -DCMAKE_SHARED_LINKER_FLAGS="-Wl,--as-needed" \
            -DPLAYER_TARGET_PLATFORM=libretro \
            -DPLAYER_BUILD_LIBLCF=ON \
            -DBUILD_SHARED_LIBS=ON \
            -DPLAYER_ENABLE_TESTS=OFF \
            -DPLAYER_ENABLE_BENCHMARKS=OFF \
            -DLIBLCF_ENABLE_TESTS=OFF \
            -DLIBLCF_ENABLE_TOOLS=OFF \
            -DLIBLCF_UPDATE_MIMEDB=OFF \
            -DLIBLCF_WITH_ICU=ON \
            -DLIBLCF_WITH_XML=ON \
            -DPLAYER_WITH_FREETYPE=ON \
            -DPLAYER_WITH_HARFBUZZ=OFF \
            -DPLAYER_WITH_MPG123=ON \
            -DPLAYER_WITH_LIBSNDFILE=ON \
            -DPLAYER_WITH_OGGVORBIS=ON \
            -DPLAYER_WITH_OPUS=OFF \
            -DPLAYER_WITH_WILDMIDI=OFF \
            -DPLAYER_WITH_FLUIDSYNTH=OFF \
            -DPLAYER_WITH_FLUIDLITE=OFF \
            -DPLAYER_WITH_XMP=ON \
            -DPLAYER_WITH_SPEEXDSP=ON \
            -DPLAYER_WITH_LHASA=ON \
            -DPLAYER_ENABLE_FMMIDI=ON \
            -DPLAYER_ENABLE_DRWAV=ON > /tmp/cmake.log 2>&1 || {
            tail -100 /tmp/cmake.log >&2
            exit 1
        }

        ninja -C /tmp/build -j"$jobs" easyrpg_libretro > /tmp/ninja.log 2>&1 || {
            tail -100 /tmp/ninja.log >&2
            exit 1
        }

        so=/tmp/build/easyrpg_libretro.so
        [ -f "$so" ] || { echo "missing $so" >&2; exit 1; }
        strip --strip-unneeded "$so"

        readelf -h "$so" | grep -q "Machine:.*AArch64"
        nm -D --defined-only "$so" | grep -q " retro_get_system_info$" || {
            echo "easyrpg_libretro.so does not export retro_get_system_info" >&2
            exit 1
        }
        needed=$(readelf -dW "$so" | sed -n "s/.*(NEEDED).*\[\(.*\)\]/\1/p" | tr "\n" " ")
        echo "easyrpg DT_NEEDED: $needed"
        for bad in liblcf libX11 libwayland libQt libavcodec libpulse libvulkan libSDL libharfbuzz libglib; do
            case "$needed" in
                *"$bad"*) echo "unexpected DT_NEEDED $bad in easyrpg" >&2; exit 1 ;;
            esac
        done

        mkdir -p /tmp/stage/usr/lib/aarch64-linux-gnu/libretro \
                 /tmp/stage/usr/share/doc/libretro-easyrpg \
                 /tmp/stage/usr/share/doc/liblcf
        install -m 0644 "$so" /tmp/stage/usr/lib/aarch64-linux-gnu/libretro/easyrpg_libretro.so
        {
            echo "Upstream-Name: EasyRPG Player"
            echo "Source: https://github.com/EasyRPG/Player"
            echo "License: GPL-3.0-or-later"
            echo ""
            cat /tmp/src/COPYING
        } > /tmp/stage/usr/share/doc/libretro-easyrpg/copyright
        {
            echo "Upstream-Name: liblcf"
            echo "Source: https://github.com/EasyRPG/liblcf"
            echo "License: MIT"
            echo ""
            cat /tmp/src/lib/liblcf/COPYING
        } > /tmp/stage/usr/share/doc/liblcf/copyright
    '

mkdir -p "$(dirname "/out/$out")"
tar --sort=name --owner=0 --group=0 --numeric-owner \
    --mtime="@$SOURCE_DATE_EPOCH" -I 'gzip -n' -cf "/out/$out" -C "$sysroot/tmp/stage" usr
