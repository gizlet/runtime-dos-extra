#!/usr/bin/env python3
"""Generates tiny 100% synthetic DOS test payloads (no copyrighted game data)."""

from pathlib import Path
import sys
import zipfile


def main() -> None:
    if len(sys.argv) != 2:
        sys.exit(f"usage: {sys.argv[0]} OUT_DIR")
    out = Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)

    # 4-byte 16-bit x86 real-mode COM program: NOP; NOP; JMP $-2 (idle loop).
    com_bytes = b"\x90\x90\xeb\xfc"
    (out / "demo.com").write_bytes(com_bytes)

    with zipfile.ZipFile(out / "demo.dosz", "w", zipfile.ZIP_STORED) as zf:
        info = zipfile.ZipInfo("DEMO.COM", date_time=(1980, 1, 1, 0, 0, 0))
        zf.writestr(info, com_bytes)


if __name__ == "__main__":
    main()
