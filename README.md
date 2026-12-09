<h1 align="center">
  <img src="assets/branding/readme-logo.webp" alt="Denial Logo" width="64" height="64" align="absmiddle">&nbsp;&nbsp;Denial
</h1>

<p align="center">
  <strong>A Windows-style stacking desktop fork of <a href="https://github.com/denialwm/denial">Denial</a> — a Flutter-native Wayland compositor.</strong>
</p>

<p align="center">
  <a href="https://github.com/Hachimi2333/denial/tree/custom"><img alt="Default branch: custom" src="https://img.shields.io/badge/branch-custom-8b5cf6?style=flat-square"></a>
  <a href="https://github.com/denialwm/denial"><img alt="Upstream: denialwm/denial" src="https://img.shields.io/badge/upstream-denialwm%2Fdenial-52525b?style=flat-square"></a>
  <a href="LICENSE"><img alt="License: GPL-3.0-or-later" src="https://img.shields.io/badge/license-GPL--3.0--or--later-blue?style=flat-square"></a>
</p>

<p align="center">
  <strong>English</strong> | <a href="README.zh-CN.md" lang="zh-CN">简体中文</a>
</p>

## Overview

This repository is a personal fork of [Denial](https://github.com/denialwm/denial) (a Rust/Smithay Wayland compositor with an embedded Flutter shell and GPUI system apps, originally created by Doctor Logix).

Upstream Denial is heavily oriented around tiling and scrolling workflows. This fork shifts the default experience toward a **Windows-style stacking desktop environment**—retaining Denial's native glass aesthetic, smooth motion, and clean upstream synchronization while refining traditional floating window ergonomics and fixing daily-use bugs.

## Changes from Upstream

### Desktop & Windowing

- **Default stacking workflow**: Uses stacking window management out of the box and hides tiling/scrolling layout switchers and scrolling-only options in GPUI Settings and Welcome.
- **Built-in bottom taskbar & deduplicated top monitor bar**: Vendors the official [`denial_taskbar`](plugins/denial_taskbar) plugin as a built-in bottom taskbar (with live center/left icon alignment in Settings), and trims [`denial_top_bar`](plugins/denial_top_bar) into an optional top monitor bar showing only media playback, GPU, and CPU telemetry with zero overlap.
- **Aero Snap with native glass preview**: Drag windows to the left/right edges for half-screen snapping, any of the four corners for quarter-screen snapping, or the top edge to maximize, complete with Denial glass preview animations.
- **Traditional floating ergonomics**:
  - Built-in window frames enabled by default (`windowFrames = true`, `maximizePadding = 0`) with a 3-item glass titlebar right-click menu (Restore/Maximize, Minimize, Close).
  - Smart centered cascade placement for newly opened floating windows.
  - Windows-familiar shortcuts (`Alt+Tab` / `Alt+Shift+Tab`, `Alt+F4`, `Super+D` Show Desktop, `Super+I` Settings) migrated alongside existing Denial bindings.

### Bug Fixes

- **CSD titlebars & GTK 3-button layout**: Honors explicit `xdg-decoration` `ClientSide` requests and defaults unbound Wayland clients to client-drawn titlebars so Firefox, GTK, and Electron apps no longer get duplicate Denial titlebars; publishes `:minimize,maximize,close` through `denial-portal` and GTK3/GTK4 theming sync.
- **Unmaximize / unsnap drag restore**: Dragging the titlebar of a maximized or Aero-snapped window restores its floating dimensions proportionally under the pointer (with a 6 px drag threshold and a 75% work-area fallback if no smaller floating size was saved).
- **CSD maximize state & GTK 4 drag-unsnap**: Preserves `xdg_toplevel::State::Maximized` across Flutter's identical `ConfigureWindow` echo so CSD maximize/restore buttons stay in sync, and ignores inactive client `Unfullscreen`/`Unmaximize` requests (preventing GTK 4's unconditional `unset_fullscreen` before headerbar drags from clearing snapped window restore state).

### Fork Infrastructure & Workflow

- **Single-repo subtree management**: Tracks `vendor/denial-apps/`, `vendor/gpui-touch/`, and `plugins/denial_taskbar/` in-tree via `git subtree --squash` (keeping `main` as a clean mirror of `upstream/main` and landing all fork work on `custom`).
- **Prebuilt Flutter Engine reuse**: Reuses the GPG-verified official `denial-flutter-engine` and `denial-plugin-manager` build kit from `packages.denialwm.org`—no `depot_tools` or 40 GB+ C++ engine build required.
- **Self-hosting `.deb` tooling ([`tools/denial-custom`](tools/denial-custom))**: Registers the GDM3 session as `Denial-Hachimi2333` (preserving `DesktopNames=Denial`), provides fast incremental builds, `zstd` `.deb` packaging, atomic `apt` upgrades, retained `.deb` rollback, `SIGUSR1` live Flutter shell reload, and automated upstream/subtree syncing.

## Quick Start (Ubuntu)

After installing the system packages and Rust `1.98.0` toolchain listed in [docs/CUSTOM_FORK.md](docs/CUSTOM_FORK.md#6-target-workstation-and-toolchain-baseline):

```bash
# 1. One-time bootstrap: verify and unpack the official prebuilt Flutter engine & compiler kit
tools/denial-custom setup-kit

# 2. Full local build (compositor + Flutter shell + Settings/Polkit/denial-plugins + plugin kit)
tools/denial-custom build --all

# 3. Build local .deb packages and install atomically
tools/denial-custom deb
tools/denial-custom install

# 4. Verify installed binaries, engine SHA-256, session entry, and DRM detection
tools/denial-custom check
```

### Daily Iteration

```bash
# Flutter shell changes (dart_shell/, packages/, plugins/) — live in-process reload, no logout needed
tools/denial-custom build --shell --kit && tools/denial-custom deb && tools/denial-custom install && tools/denial-custom reload-shell

# Settings / Polkit / Plugin Manager changes (vendor/denial-apps/) — reopen the app after install
tools/denial-custom build --settings && tools/denial-custom deb && tools/denial-custom install

# Rust compositor changes (compositor/) — takes effect on next login
tools/denial-custom build --compositor && tools/denial-custom deb && tools/denial-custom install

# List retained .deb builds or roll back to a previous version
tools/denial-custom rollback
tools/denial-custom rollback <VERSION>

# Sync upstream Denial, vendor/ subtrees, and plugins/denial_taskbar
tools/denial-custom sync-upstream
tools/denial-custom sync-taskbar
```

## Documentation

- [Fork Technical Guide](docs/CUSTOM_FORK.md) — branch topology, `git subtree` workflow, prebuilt engine verification, and Ubuntu 26.04 baseline
- [Repository Agent Guide](AGENTS.md) — build boundaries, testing commands, and safety rules
- [Upstream Documentation Index](docs/README.md) — full upstream Denial docs
- [Architecture](docs/architecture.md) — compositor and embedded Flutter shell design
- [Building from Source](docs/BUILDING.md) — full upstream C++ Flutter/Skia engine build guide

## License & Attributions

- **Source code**: Licensed under [GPL-3.0-or-later](LICENSE). Full credit for Denial belongs to the upstream [denialwm/denial](https://github.com/denialwm/denial) project and Doctor Logix.
- **README animated logo** ([`assets/branding/readme-logo.webp`](assets/branding/readme-logo.webp)): Sourced from the *Denia EmoteLab* animated emote pack (**达妮娅捏捏表情包**, character Denia from *Wuthering Waves*) at [Wuwa Emoji Archive (呜哇小站 / 表情包仓鼠库)](https://emoji.wuwa.games/archives/daniya-emotelab-eyes-large-merged-20261005) (credited to 鸣潮二创社区, commissioned by Rhaast, created with EmoteLab). Licensed separately under [CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/) (Attribution-NonCommercial-ShareAlike 4.0 International); this media license applies only to the README logo asset and does not alter the GPL-3.0-or-later license of the source code.
