# runtime-dos-extra

`io.gizlet.runtime-dos-extra`: Shared RetroArch 1.22.2 + DOSBox Pure, EasyRPG Player, TyrQuake, ECWolf, NXEngine, Cannonball, Dinothawr & XRick runtime for Gizlet OS (`dos`, `easyrpg`, classic indie engines).

## Architecture
- `gizlet.toml`: Schema 3 `kind = "runtime"` manifest (`runtime = 1`, `entry = "bin/launch"`, `rootfs = "runtime.sqfs"`, `target = "aarch64-unknown-linux-gnu"`, `tier = "lite"`).
- `MODULE.bazel`: Pins `@gizlet_os` (`d5a50933b374918d328e13f5604b514b26dc565f`), Debian `forky` (`20261208T000000Z`) lockfiles, all 10 upstream source tarballs (`dosbox-pure`, `EasyRPG/Player`, `EasyRPG/liblcf`, `libretro-common`, `tyrquake`, `ecwolf`, `nxengine-libretro`, `cannonball`, `Dinothawr`, `xrick-libretro`), and pinned `libretro/retroarch-assets` `v1.22.0` RGUI CJK/Cyrillic/Latin-extended bitmap fonts (`runtime/rgui_fonts.{bzl,lock.json}`) with SHA-256.
- `runtime/`: Separate Bazel `krun_action` targets for RetroArch (`:retroarch`), DOSBox Pure (`:core_dosbox_pure`), EasyRPG (`:core_easyrpg`, static `liblcf` + `retro_common`), the 6 indie cores (`:cores_indie`), static C runner (`:launcher`), dlopen probe (`:core_probe`), and deterministic zstd SquashFS assembly (`:runtime`, bundling RGUI bitmap fonts into `/usr/share/libretro/assets/rgui/font/`).
- `src/`: Static ARM64 C runner (`main.c`, `cli.c`, `container.c`, `input_cfg.c`) with unit tests (`test_runner.c`) covering all 8 cores, aliases, unique/ambiguous extension routing, path validation, `GIZLET_LANG` → `user_language` + Runtime 1 `GizletSans-Regular.ttf` OSD font sync, and input config generation.
- `tests/`: Bazel VM smoke test (`smoke.sh`) verifying zero duplicate Runtime 1 libs, `ld.so --list` and `dlopen(RTLD_NOW)` + `retro_get_system_info` for all 8 cores, QEMU Cortex-A35 120-frame DOSBox Pure run on synthetic `demo.dosz`, non-root UID 20001 + `NoNewPrivs=1`, PipeWire bind mount/env, and SIGTERM orphan-free cleanup; plus host ARM64 `.gzl` verification (`host_smoke.sh`).

## Invariants
- Never duplicate Runtime 1 libraries (`libc6`, `ld-linux-aarch64.so.1`, `libstdc++`, `libgcc_s`, Mesa/EGL/GLES/GBM/DRM/LLVM, ALSA, PipeWire, SDL2, `libudev1`, `zlib1g`, `libzstd1`, `libflac14`, `libfreetype6`, `libpng16-16t64`, `libogg0`, `libvorbis0a`, `libmpg123-0t64`, `gconv`) or absolute symlinks in `runtime.sqfs`.
- Keep all writable state inside `GIZLET_SAVE_DIR` (`/save`) and `/tmp`; run unprivileged (UID 20001+, `NoNewPrivs=1`, no `/dev/uinput`).
- Never commit copyrighted ROMs, game data, BIOS files, or credentials. Keep `runtime/upstream_sources.json`, `runtime/rgui_fonts.lock.json`, `MODULE.bazel`, `NOTICE.md`, and `dist/sources/*-source.tar` in sync whenever updating upstream pins.
- Commands: `./scripts/dev.sh build`, `./scripts/dev.sh test`, `./scripts/dev.sh package`, `./scripts/dev.sh smoke`.
