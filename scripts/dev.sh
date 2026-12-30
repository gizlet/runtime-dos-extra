#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
project=$PWD
dist=${GIZLET_DIST:-"$project/dist"}
python=${PYTHON:-python3}
bazel=${BAZEL:-bazel}
if ! command -v "$bazel" >/dev/null 2>&1 && [ -x /opt/homebrew/bin/bazel ]; then
    bazel=/opt/homebrew/bin/bazel
fi
target=aarch64-unknown-linux-gnu

UPSTREAM_TARGETS="
@dosbox_pure_src//file
@easyrpg_player_src//file
@easyrpg_liblcf_src//file
@easyrpg_libretro_common_src//file
@tyrquake_src//file
@ecwolf_src//file
@nxengine_src//file
@cannonball_src//file
@dinothawr_src//file
@xrick_src//file
"

extract_docs_from_sqfs() {
    sqfs=$1
    out_docs=$2
    if command -v unsquashfs >/dev/null 2>&1; then
        unsquashfs -q -no-xattrs -d "$out_docs" "$sqfs" usr/share/doc
        return
    fi
    mkdir -p "$out_docs/usr/share/doc"
}

case ${1:-} in
    build)
        "$bazel" build \
            //runtime:retroarch \
            //runtime:core_dosbox_pure \
            //runtime:core_easyrpg \
            //runtime:cores_indie \
            //runtime:launcher \
            //runtime:runtime
        ;;
    test)
        for script in scripts/dev.sh scripts/ci.sh \
            runtime/build_sysroot.sh runtime/build_retroarch.sh \
            runtime/build_dosbox_pure.sh runtime/build_easyrpg.sh \
            runtime/build_indie_cores.sh runtime/build_launcher.sh \
            runtime/build_core_probe.sh runtime/build_alsa_test_plugin.sh \
            runtime/build_runtime.sh \
            tests/smoke.sh tests/host_smoke.sh; do
            sh -n "$script"
        done
        "$bazel" test --test_output=errors //...
        ;;
    package)
        if [ "$#" -gt 2 ] || [ "${2:-$target}" != "$target" ]; then
            echo "This project packages $target." >&2
            exit 2
        fi
        # shellcheck disable=SC2086
        "$bazel" build //runtime:launcher //runtime:runtime @rgui_fonts//:files $UPSTREAM_TARGETS
        mkdir -p "$dist" "$dist/sources"
        staging=$(mktemp -d)
        docs_tmp=$(mktemp -d)
        trap 'rm -rf "$staging" "$docs_tmp"' EXIT
        mkdir -p "$staging/bin" "$staging/licenses"
        install -m 755 bazel-bin/runtime/launch "$staging/bin/launch"
        install -m 644 bazel-bin/runtime/runtime.sqfs "$staging/runtime.sqfs"
        install -m 644 LICENSE "$staging/licenses/io.gizlet.runtime-dos-extra-MIT.txt"
        "$python" scripts/manifest.py gizlet.toml "$staging/manifest.json"
        version=$("$python" -c 'import json, sys; print(json.load(open(sys.argv[1]))["version"])' "$staging/manifest.json")

        extract_docs_from_sqfs "$staging/runtime.sqfs" "$docs_tmp"
        "$python" scripts/notice.py \
            runtime/sources.lock.json \
            runtime/upstream_sources.json \
            runtime/rgui_fonts.lock.json \
            "$docs_tmp/usr/share/doc" \
            "$version" \
            "$staging/NOTICE.md"
        cp "$staging/NOTICE.md" "$dist/sources/io.gizlet.runtime-dos-extra-$version-NOTICE.md"

        "$python" scripts/pack.py "$staging" "$dist"

        execroot=$("$bazel" info execution_root)
        upstream_files=""
        for tgt in $UPSTREAM_TARGETS @rgui_fonts//:files; do
            for rel in $("$bazel" cquery --output=files "$tgt"); do
                upstream_files="$upstream_files $execroot/$rel"
            done
        done
        # shellcheck disable=SC2086
        "$python" scripts/sources.py \
            runtime/sources.lock.json \
            runtime/upstream_sources.json \
            runtime/rgui_fonts.lock.json \
            "$version" \
            "$dist/sources/io.gizlet.runtime-dos-extra-$version-source.tar" \
            $upstream_files
        ls -lh "$dist" "$dist/sources"
        ;;
    smoke)
        if [ "$(uname -s)/$(uname -m)" != Linux/aarch64 ]; then
            echo "Run host smoke test on ARM64 Linux." >&2
            exit 2
        fi
        exec sh "$project/tests/host_smoke.sh" "$dist"
        ;;
    *)
        echo "Usage: $0 build|test|package [TARGET]|smoke" >&2
        exit 2
        ;;
esac
