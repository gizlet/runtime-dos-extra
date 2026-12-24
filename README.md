# runtime-dos-extra (`io.gizlet.runtime-dos-extra`)

Shared RetroArch 1.22.2 Schema 3 runtime (`kind = "runtime"`, `runtime = 1`, `tier = "lite"`) for Gizlet OS covering MS-DOS, RPG Maker 2000/2003, and classic open-source indie/FPS engines.

## Bundled libretro cores

All 8 cores are compiled from pinned upstream sources inside a reproducible Debian `forky` (`20261208T000000Z`) ARM64 sysroot and linked directly against Gizlet OS Runtime 1 (`libc6`, `libstdc++6`, `libgcc-s1`, Mesa/EGL/GLES/GBM/DRM, ALSA, PipeWire, `libudev1`, `zlib1g`, `libzstd1`, `libflac14`, `libfreetype6`, `libpng16-16t64`, `libogg0`, `libvorbis0a`, `libmpg123-0t64`) without duplicating system libraries.

| Core (`--core`) | Aliases | Shared object | Supported extensions | Upstream |
| --- | --- | --- | --- | --- |
| `dosbox_pure` | `dosbox-pure`, `dos`, `dosbox` | `dosbox_pure_libretro.so` | `.dosz`, `.zip` (default), `.exe` (default), `.com`, `.bat`, `.iso`, `.cue`, `.img`, `.ima`, `.vhd`, `.m3u` | `schellingb/dosbox-pure` (`1.0-preview6`) |
| `easyrpg` | `easyrpg_player`, `easyrpg-player`, `rpg2k`, `rpg2k3` | `easyrpg_libretro.so` | `.ldb`, `.easyrpg`, `.zip` (with `--core easyrpg`) | `EasyRPG/Player` + `EasyRPG/liblcf` (`0.8.2`) |
| `tyrquake` | `quake` | `tyrquake_libretro.so` | `.pak` | `libretro/tyrquake` (`6ece21d7`) |
| `ecwolf` | `wolf3d`, `wolfenstein3d` | `ecwolf_libretro.so` | `.wl6`, `.wl1`, `.sod`, `.sdm`, `.n3d`, `.pk3`, `.ecwolf` | `libretro/ecwolf` (`0cccd9a8`) |
| `nxengine` | `cavestory`, `cave-story` | `nxengine_libretro.so` | `Doukutsu.exe` (with `--core nxengine`) | `libretro/nxengine-libretro` (`fd1c0686`) |
| `cannonball` | `outrun` | `cannonball_libretro.so` | `.88`, `.game` (with `--core cannonball`) | `libretro/cannonball` (`2e3aa8b7`) |
| `dinothawr` | — | `dinothawr_libretro.so` | `.game` (with `--core dinothawr`) | `libretro/Dinothawr` (`62d3e1ec`) |
| `xrick` | `rickdangerous` | `xrick_libretro.so` | `.zip` (with `--core xrick`) | `libretro/xrick-libretro` (`fcfde362`) |

## Runner contract

```sh
bin/launch run --dir=<app_or_payload_dir> --entry=<relpath> --save=<save_dir> \
  [-- [--core <core>] [retroarch args...]]
```

- Runs unprivileged (UID 20001+, `NoNewPrivs=1`, dropped capabilities, private user + PID + mount namespaces) when `GIZLET_RUNNER_ROOT` is provided by Gizlet OS.
- Isolates all writable RetroArch state, saves, states, remaps, and logs under `--save` (`GIZLET_SAVE_DIR`).
- Binds `/run/pipewire` read-only (`ro,nosuid,nodev,noexec`) when present and exports PipeWire + ALSA environment variables pointing at Runtime 1.
- Resolves per-profile controller/keyboard bindings via `gizlet input resolve --sh` (with built-in Gizlet v1 defaults).
- Forwards `SIGTERM`/`SIGINT` to the container PID 1 supervisor and reaps all descendants with zero orphans.

## Building, testing, and packaging

```sh
./scripts/dev.sh build     # Build RetroArch, all 8 cores, static bin/launch, and runtime.sqfs
./scripts/dev.sh test      # Run C unit tests and VM smoke tests (all 8 cores dlopen + DOSBox Pure 120-frame + non-root E2E)
./scripts/dev.sh package   # Build dist/io.gizlet.runtime-dos-extra-*.gzl, NOTICE.md, and *-source.tar
./scripts/dev.sh smoke     # Host ARM64 Linux GZL verification (root self-mount + non-root UID 20001)
```

## Licensing and corresponding source

- No copyrighted game ROMs, BIOS files, or commercial assets are included.
- RetroArch is GPL-3.0-or-later; each core and library retains its upstream license under `/usr/share/doc/<pkg>/copyright` inside `runtime.sqfs`.
- `bin/launch` and packaging scripts are MIT licensed (`LICENSE`).
- Releases attach `io.gizlet.runtime-dos-extra-<version>-NOTICE.md` and `io.gizlet.runtime-dos-extra-<version>-source.tar` containing all pinned upstream tarballs, Debian sources (including `retroarch` and `glibc`), and repository build files.
