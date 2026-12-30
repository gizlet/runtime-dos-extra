#!/usr/bin/env python3
"""Writes NOTICE.md for io.gizlet.runtime-dos-extra from lockfiles and runtime docs.

Usage: notice.py SOURCES_LOCK UPSTREAM_SOURCES RGUI_FONTS_LOCK DOC_DIR VERSION OUTPUT_MD
"""

import json
from pathlib import Path
import re
import sys


def licenses(doc_dir: Path, package: str) -> str:
    copyright_file = doc_dir / package / "copyright"
    if not copyright_file.is_file():
        return ""
    found = []
    text = copyright_file.read_text(encoding="utf-8", errors="replace")
    for match in re.finditer(r"^License:\s*(\S.*)$", text, re.M):
        name = match.group(1).strip()
        if name not in found:
            found.append(name)
    return ", ".join(found[:6])


def main() -> None:
    if len(sys.argv) != 7:
        sys.exit(f"usage: {sys.argv[0]} SOURCES_LOCK UPSTREAM_SOURCES RGUI_FONTS_LOCK DOC_DIR VERSION OUTPUT_MD")

    sources_lock_path, upstream_path, rgui_fonts_path, doc_dir, version, output = (
        Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3]),
        Path(sys.argv[4]), sys.argv[5], Path(sys.argv[6]),
    )
    lock = json.loads(sources_lock_path.read_text(encoding="utf-8"))
    upstreams = json.loads(upstream_path.read_text(encoding="utf-8"))["upstreams"]
    rgui_fonts = json.loads(rgui_fonts_path.read_text(encoding="utf-8"))
    snapshot = lock["snapshot"]
    sources = lock["sources"]
    release = f"https://github.com/gizlet/runtime-dos-extra/releases/tag/v{version}"

    installed = sorted(p.name for p in doc_dir.iterdir() if p.is_dir()) if doc_dir.is_dir() else []
    lines = [
        f"# DOS & Extra Engines Runtime {version} for Gizlet OS: notices",
        "",
        "This Schema 3 `kind = \"runtime\"` package contains RetroArch 1.22.2 (built from Debian",
        "`forky` source `retroarch`), 8 open-source libretro cores built from pinned upstream",
        "sources (`dosbox_pure`, `easyrpg`, `tyrquake`, `ecwolf`, `nxengine`, `cannonball`,",
        "`dinothawr`, `xrick`), and non-Runtime-1 Debian packages from",
        f"https://snapshot.debian.org/archive/debian/{snapshot}/.",
        "It reuses Gizlet OS Runtime 1 (`libc6`, `libstdc++6`, `libgcc-s1`, Mesa/EGL/GLES/GBM/DRM,",
        "ALSA, PipeWire, SDL2, `libudev1`, `zlib1g`, `libzstd1`, `libflac14`, `libfreetype6`,",
        "`libpng16-16t64`, `libogg0`, `libvorbis0a`, `libmpg123-0t64`) and contains no copyrighted",
        "games, ROMs, BIOS/firmware files, or game assets.",
        "",
        "RetroArch is free software under the GNU General Public License, version 3 or later.",
        "Each libretro core and runtime library keeps its own license; the full copyright and",
        "license text of every included component is stored inside `runtime.sqfs` under",
        "`/usr/share/doc/<package>/copyright`.",
        "The Gizlet `bin/launch` runner and packaging scripts are licensed under the MIT License.",
        "",
        "## Corresponding source",
        "",
        f"The complete corresponding source is attached to {release} as",
        f"`io.gizlet.runtime-dos-extra-{version}-source.tar`: every upstream core tarball,",
        "the pinned `retroarch-assets` RGUI bitmap fonts and notices, and every",
        "Debian source package listed below (including `retroarch`, all 8 cores, `liblcf`,",
        "`libretro-common`, all shipped runtime libraries, and `glibc` for static `bin/launch`)",
        "together with this repository's packaging scripts, C runner sources, and Bazel/Debian",
        "lockfiles.",
        "",
        "### Upstream core sources",
        "",
        "| Component | Version / Commit | License | Upstream |",
        "| --- | --- | --- | --- |",
    ]
    for item in upstreams:
        lines.append(f"| {item['name']} | `{item['version']}` | {item['license']} | {item['repo']} |")
    lines.append(
        f"| {rgui_fonts['name']} (rgui/font) | `{rgui_fonts['version']} ({rgui_fonts['commit'][:12]})` "
        f"| {rgui_fonts['license']} | https://github.com/libretro/retroarch-assets |"
    )

    lines += [
        "",
        "### Debian source packages",
        "",
        "| Source package | Version |",
        "| --- | --- |",
    ]
    for src in sources:
        lines.append(f"| {src['name']} | {src['version']} |")

    lines += [
        "",
        "## Installed packages and their licenses",
        "",
        "| Package | Licenses (from its copyright file) |",
        "| --- | --- |",
    ]
    for pkg in installed:
        lines.append(f"| {pkg} | {licenses(doc_dir, pkg) or 'see its copyright file'} |")

    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text("\n".join(lines) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
