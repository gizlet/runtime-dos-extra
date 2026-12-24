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
        gcc -std=c11 -O2 -shared -fPIC -DPIC -Wall -Wextra -Werror \
            -ffile-prefix-map=/in/src/= \
            /in/src/alsa_test_plugin.c -lasound -o /tmp/libasound_module_pcm_testpw.so
        readelf -h /tmp/libasound_module_pcm_testpw.so | grep -q "Machine:.*AArch64"
    '

mkdir -p "$(dirname "/out/$out")"
install -m 0644 "$sysroot/tmp/libasound_module_pcm_testpw.so" "/out/$out"
