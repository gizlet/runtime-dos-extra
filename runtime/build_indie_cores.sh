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
        jobs=$(nproc 2>/dev/null || echo 4)
        mkdir -p /tmp/stage/usr/lib/aarch64-linux-gnu/libretro

        verify_core() {
            name=$1
            so=$2
            [ -f "$so" ] || { echo "missing built core $so" >&2; exit 1; }
            strip --strip-unneeded "$so"
            readelf -h "$so" | grep -q "Machine:.*AArch64"
            nm -D --defined-only "$so" | grep -q " retro_get_system_info$" || {
                echo "$name does not export retro_get_system_info" >&2
                exit 1
            }
            needed=$(readelf -dW "$so" | sed -n "s/.*(NEEDED).*\[\(.*\)\]/\1/p" | tr "\n" " ")
            echo "$name DT_NEEDED: $needed"
            for bad in libX11 libwayland libQt libavcodec libpulse libvulkan libSDL; do
                case "$needed" in
                    *"$bad"*) echo "unexpected DT_NEEDED $bad in $name" >&2; exit 1 ;;
                esac
            done
            install -m 0644 "$so" "/tmp/stage/usr/lib/aarch64-linux-gnu/libretro/${name}_libretro.so"
        }

        # 1. TyrQuake
        mkdir -p /tmp/build/tyrquake
        tar --strip-components=1 -xzf /in/source/tyrquake-*.tar.gz -C /tmp/build/tyrquake
        make -C /tmp/build/tyrquake -j"$jobs" platform=unix GIT_VERSION=" 6ece21d7" > /tmp/tyrquake.log 2>&1 || {
            tail -80 /tmp/tyrquake.log >&2; exit 1;
        }
        verify_core tyrquake /tmp/build/tyrquake/tyrquake_libretro.so
        mkdir -p /tmp/stage/usr/share/doc/libretro-tyrquake
        {
            echo "Upstream-Name: TyrQuake"
            echo "Source: https://github.com/libretro/tyrquake"
            echo "License: GPL-2.0-or-later"
            echo ""
            cat /tmp/build/tyrquake/LICENSE.txt
        } > /tmp/stage/usr/share/doc/libretro-tyrquake/copyright

        # 2. ECWolf
        mkdir -p /tmp/build/ecwolf
        tar --strip-components=1 -xzf /in/source/ecwolf-*.tar.gz -C /tmp/build/ecwolf
        make -C /tmp/build/ecwolf/src/libretro -j"$jobs" platform=unix > /tmp/ecwolf.log 2>&1 || {
            tail -80 /tmp/ecwolf.log >&2; exit 1;
        }
        verify_core ecwolf /tmp/build/ecwolf/src/libretro/ecwolf_libretro.so
        mkdir -p /tmp/stage/usr/share/doc/libretro-ecwolf
        {
            cat /tmp/build/ecwolf/docs/copyright
            echo ""
            cat /tmp/build/ecwolf/docs/license-gpl.txt
        } > /tmp/stage/usr/share/doc/libretro-ecwolf/copyright

        # 3. NXEngine
        mkdir -p /tmp/build/nxengine
        tar --strip-components=1 -xzf /in/source/nxengine-*.tar.gz -C /tmp/build/nxengine
        make -C /tmp/build/nxengine -j"$jobs" platform=unix > /tmp/nxengine.log 2>&1 || {
            tail -80 /tmp/nxengine.log >&2; exit 1;
        }
        verify_core nxengine /tmp/build/nxengine/nxengine_libretro.so
        mkdir -p /tmp/stage/usr/share/doc/libretro-nxengine
        {
            echo "Upstream-Name: NXEngine (libretro)"
            echo "Source: https://github.com/libretro/nxengine-libretro"
            echo "License: GPL-3.0-only"
            echo ""
            cat /tmp/build/nxengine/nxengine/LICENSE
        } > /tmp/stage/usr/share/doc/libretro-nxengine/copyright

        # 4. Cannonball
        mkdir -p /tmp/build/cannonball
        tar --strip-components=1 -xzf /in/source/cannonball-*.tar.gz -C /tmp/build/cannonball
        make -C /tmp/build/cannonball -j"$jobs" platform=unix GIT_VERSION=" 2e3aa8b7" > /tmp/cannonball.log 2>&1 || {
            tail -80 /tmp/cannonball.log >&2; exit 1;
        }
        verify_core cannonball /tmp/build/cannonball/cannonball_libretro.so
        mkdir -p /tmp/stage/usr/share/doc/libretro-cannonball
        {
            echo "Upstream-Name: Cannonball"
            echo "Source: https://github.com/libretro/cannonball"
            echo "License: Non-Commercial"
            echo ""
            cat /tmp/build/cannonball/docs/license.txt
        } > /tmp/stage/usr/share/doc/libretro-cannonball/copyright

        # 5. Dinothawr
        mkdir -p /tmp/build/dinothawr
        tar --strip-components=1 -xzf /in/source/dinothawr-*.tar.gz -C /tmp/build/dinothawr
        make -C /tmp/build/dinothawr -j"$jobs" platform=unix GIT_VERSION=" 62d3e1ec" > /tmp/dinothawr.log 2>&1 || {
            tail -80 /tmp/dinothawr.log >&2; exit 1;
        }
        verify_core dinothawr /tmp/build/dinothawr/dinothawr_libretro.so
        mkdir -p /tmp/stage/usr/share/doc/libretro-dinothawr
        {
            echo "Upstream-Name: Dinothawr"
            echo "Source: https://github.com/libretro/Dinothawr"
            echo "License: Non-Commercial"
            echo ""
            cat /tmp/build/dinothawr/LICENSE
        } > /tmp/stage/usr/share/doc/libretro-dinothawr/copyright

        # 6. XRick
        mkdir -p /tmp/build/xrick
        tar --strip-components=1 -xzf /in/source/xrick-*.tar.gz -C /tmp/build/xrick
        make -C /tmp/build/xrick -f Makefile.libretro -j"$jobs" platform=unix > /tmp/xrick.log 2>&1 || {
            tail -80 /tmp/xrick.log >&2; exit 1;
        }
        verify_core xrick /tmp/build/xrick/xrick_libretro.so
        mkdir -p /tmp/stage/usr/share/doc/libretro-xrick
        {
            echo "Upstream-Name: XRick (libretro)"
            echo "Source: https://github.com/libretro/xrick-libretro"
            echo "License: Non-Commercial (GPL-spirit)"
            echo ""
            cat /tmp/build/xrick/README
        } > /tmp/stage/usr/share/doc/libretro-xrick/copyright
    '

mkdir -p "$(dirname "/out/$out")"
tar --sort=name --owner=0 --group=0 --numeric-owner \
    --mtime="@$SOURCE_DATE_EPOCH" -I 'gzip -n' -cf "/out/$out" -C "$sysroot/tmp/stage" usr
