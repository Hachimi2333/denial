<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/branding/denial-dark.svg">
    <img alt="Denial-Hachimi2333" src="assets/branding/denial.svg" width="768">
  </picture>
</h1>

<p align="center"><strong>Personal fork of <a href="https://github.com/denialwm/denial">Denial</a> — customized Wayland compositor &amp; desktop environment (<code>Denial-Hachimi2333</code>).</strong></p>

<p align="center">
  <a href="https://github.com/Hachimi2333/denial/tree/custom"><img alt="Default branch: custom" src="https://img.shields.io/badge/branch-custom-8b5cf6?style=flat-square"></a>
  <a href="https://github.com/denialwm/denial"><img alt="Upstream: denialwm/denial" src="https://img.shields.io/badge/upstream-denialwm%2Fdenial-52525b?style=flat-square"></a>
  <a href="LICENSE"><img alt="License: GPL-3.0-or-later" src="https://img.shields.io/badge/license-GPL--3.0--or--later-blue?style=flat-square"></a>
</p>

<p align="center"><strong>English</strong> | <a href="README.zh-CN.md" lang="zh-CN">简体中文</a></p>

<p align="center">
  <a href="#whats-different">What's Different</a> ·
  <a href="#repository-layout">Repository Layout</a> ·
  <a href="#quick-start-ubuntu">Quick Start</a> ·
  <a href="docs/CUSTOM_FORK.md">Fork Technical Guide</a> ·
  <a href="docs/README.md">Upstream Docs</a>
</p>

## About this fork

This is my personal fork of [Denial](https://github.com/denialwm/denial) (a Flutter-native Wayland compositor created by Doctor Logix).
The goal is to fix bugs I run into in daily use and tailor the desktop experience to my own preferences while staying easy to synchronize with upstream.

All original source code remains licensed under [GPL-3.0-or-later](LICENSE), and full credit for Denial belongs to the upstream project.

## What's different

### Infrastructure & workflow changes

- **Session entry**: installs as **`Denial-Hachimi2333`** in the display manager (GDM3) while keeping `DesktopNames=Denial` for portals and autostart compatibility.
- **Single-repo vendoring (`vendor/`)**: includes both `denial-apps` (Settings, Welcome, Polkit agent, Plugin Manager) and `gpui-touch` directly inside `vendor/` via squashed `git subtree`, so desktop apps can be edited and committed here without maintaining extra forks.
- **Prebuilt Flutter Engine reuse**: reuses the GPG-verified official `denial-flutter-engine` and `denial-plugin-manager` build kit from `packages.denialwm.org` — no `depot_tools` or 40 GB+ C++ engine build needed.
- **Self-hosting `.deb` tooling ([`tools/denial-custom`](tools/denial-custom))**: fast incremental Rust/Flutter compilation, ~1–2 s `zstd` `.deb` packaging, atomic `dpkg`/`apt` upgrades, retained `.deb` history for instant rollback, and `SIGUSR1` live Flutter shell reload without logging out.

### Desktop customizations & bug fixes

> This section tracks functional changes on top of upstream `main`.

- *(Baseline environment & packaging ready — no behavioral patches applied yet.)*

For full technical details (GPG verification chain, non-shallow `gpui-touch` subtree updates, `.deb` packaging layout, and Ubuntu 26.04 dependencies), see **[docs/CUSTOM_FORK.md](docs/CUSTOM_FORK.md)**.

## Repository layout

| Path / Branch | Purpose |
| --- | --- |
| `custom` *(default)* | Personal development branch |
| `main` | Clean unmodified mirror of `upstream/main` (`denialwm/denial`) |
| `compositor/` | Rust/Smithay Wayland compositor (`deniald`, `denialctl`, `denial-portal`) |
| `dart_shell/`, `packages/`, `plugins/` | Embedded Flutter desktop shell and built-in plugins |
| `vendor/denial-apps/` | Vendored GPUI Settings, Welcome, Polkit agent, and `denial-plugins` |
| `vendor/gpui-touch/` | Vendored GPUI Linux/touch toolkit (`git subtree --squash`) |
| `tools/denial-custom` | Personal setup, build, `.deb` packaging, install, reload, rollback, and upstream sync helper |

## Quick start (Ubuntu)

After installing the system packages and Rust `1.98.0` toolchain listed in [docs/CUSTOM_FORK.md](docs/CUSTOM_FORK.md#6-target-workstation-and-toolchain-baseline):

```bash
# 1. One-time bootstrap: verify and unpack the official prebuilt Flutter engine & compiler kit
tools/denial-custom setup-kit

# 2. Full local build (compositor + Flutter shell + Settings/Polkit/denial-plugins + plugin kit)
tools/denial-custom build --all

# 3. Build fast local .deb packages and install them
tools/denial-custom deb
tools/denial-custom install

# 4. Verify installed binaries, engine SHA-256, session entry, and DRM detection
tools/denial-custom check
```

### Daily iteration while running Denial

```bash
# Changed Flutter shell (dart_shell/ or plugins/*) — hot reload in-process, no logout needed
tools/denial-custom build --shell --kit && tools/denial-custom deb && tools/denial-custom install && tools/denial-custom reload-shell

# Changed Settings / Polkit (vendor/denial-apps/) — reopen the app after install
tools/denial-custom build --settings && tools/denial-custom deb && tools/denial-custom install

# Changed Rust compositor (compositor/) — takes effect on next login
tools/denial-custom build --compositor && tools/denial-custom deb && tools/denial-custom install

# Roll back to a previously built .deb
tools/denial-custom rollback
tools/denial-custom rollback <VERSION>

# Sync main with upstream/main, merge into custom, and update vendor/ subtrees when locked revisions move
tools/denial-custom sync-upstream
```

## Documentation

- [Fork technical reference](docs/CUSTOM_FORK.md) · [Agent instructions](AGENTS.md)
- [Upstream documentation index](docs/README.md) · [Architecture](docs/architecture.md) · [Building from source](docs/BUILDING.md)
- [License (GPL-3.0-or-later)](LICENSE)

<!--
==============================================================================
Original upstream README.md from denialwm/denial (archived below for reference)
==============================================================================

<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/branding/denial-dark.svg">
    <img alt="Denial" src="assets/branding/denial.svg" width="768">
  </picture>
</h1>

<p align="center"><strong>A Wayland compositor. We got a little carried away.</strong></p>

<p align="center">
  <a href="https://github.com/denialwm/denial/tags"><img alt="Latest tagged version" src="https://img.shields.io/github/v/tag/denialwm/denial?sort=semver&amp;style=flat-square&amp;label=version&amp;color=8b5cf6"></a>
  <a href="https://github.com/denialwm/denial/actions/workflows/branch-validation.yml?query=branch%3Amain"><img alt="Main branch build status" src="https://img.shields.io/github/actions/workflow/status/denialwm/denial/branch-validation.yml?branch=main&amp;style=flat-square&amp;label=build"></a>
  <a href="LICENSE"><img alt="License: GPL-3.0-or-later" src="https://img.shields.io/badge/license-GPL--3.0--or--later-blue?style=flat-square"></a>
  <a href="https://sponsor.denialwm.org/en"><img alt="Sponsor Denial" src="https://img.shields.io/badge/%E2%99%A5-Sponsor-ea4aaa?style=flat-square"></a>
</p>

<p align="center"><strong>English</strong> | <a href="README.zh-CN.md" lang="zh-CN">简体中文</a></p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/branding/poem-dark.svg">
    <img src="assets/branding/poem.svg" width="540" alt="Let windows glide and catch the light; make every little detail right. No config files to steal your night, no beauty you must lose to might. We built the windows. You decide the view. The finishing touch was always you.">
  </picture>
</p>

<p align="center">
  <a href="#install">Install</a> ·
  <a href="#edit-the-shell">Edit the shell</a> ·
  <a href="docs/README.md">Documentation</a>
</p>

https://github.com/user-attachments/assets/2c7335bb-7363-46b1-8e3a-0d98c36c64b1

## Features

- Stacking, tiling, and scrolling tiling layouts.
- Workspaces and touchpad gestures. Plenty of room for projects you'll
  definitely finish someday.
- Smooth animations and transitions.
- Blur and customizable glass. Subtlety is available in Settings.
- Light and dark themes. Pick an accent color or borrow one from your wallpaper.
- Settings for layouts, displays, input, shortcuts, and appearance.
  It's a desktop. You should be able to configure it with a mouse.
- [Live shell editing and hot reload](#edit-the-shell).
- Wayland apps, optional X11 support through Xwayland, multiple monitors, screenshots,
  and screen sharing.

Hyprland and niri users are welcome. We won't tell.

| Glass dashboard | Another mood |
| --- | --- |
| [![Denial desktop with a translucent dashboard and terminal visualizers](assets/screenshots/glass-dashboard.png)](assets/screenshots/glass-dashboard.png) | [![Denial desktop with a purple wallpaper, btop, app launcher, and audio visualizer](assets/screenshots/desktop-purple.png)](assets/screenshots/desktop-purple.png) |
| **Launcher, up close** | **Wuthering Waves, with company** |
| [![Glass application launcher over the desktop wallpaper](assets/screenshots/glass-launcher.png)](assets/screenshots/glass-launcher.png) | [![Wuthering Waves running with floating lava lamp and audio visualizer terminals](assets/screenshots/wuthering-waves.png)](assets/screenshots/wuthering-waves.png) |

## Support Denial

There are easier hobbies than writing a compositor. Unfortunately, we like this one.

If you like where Denial is going, help fund its development.

**[Sponsor Denial](https://sponsor.denialwm.org/en)**

## Install

Denial is in **public beta**. It runs on Linux. Someone got it running on
StarryOS's [starry-kernel](https://github.com/rcore-os/tgoskits/tree/dev/os/StarryOS/kernel)
too. Apparently one kernel wasn't enough.
Linux builds support **x86-64 and ARM64**.
Configuration and developer interfaces may change before 1.0.

First-party Linux binary packages are x86-64 and ARM64. For the distributions below,
review the [repository setup script](install.sh), then add the signed repository:

```sh
curl -fsSL https://install.denialwm.org | sh
```

Setup shows its plan and asks for confirmation before using `sudo`. Once it
finishes, install Denial with the command for your distribution:

| Distribution | Install |
| --- | --- |
| Arch Linux / CachyOS / Omarchy 4.0 | `sudo pacman -Syu denial` |
| Debian 13 / Ubuntu 24.04 LTS | `sudo apt update && sudo apt install denial` |
| Fedora 44 / 45 | `sudo dnf install denial` |

Alpine Linux 3.24 has [signed x86-64 APK downloads](docs/INSTALL.md#alpine-linux-324).
NixOS has a [first-party source flake and module](packaging/nixos/README.md).
Void Linux has also been tested [from source](docs/BUILDING.md), with no
first-party binary yet. openSUSE Tumbleweed has a
[native local RPM adapter](packaging/opensuse/README.md); publication is not
connected yet.

After installing, choose **Denial** from your display manager's session menu.
Plugin development and installation are provided separately by
`denial-plugin-manager`; see the [step-by-step plugin guide](docs/PLUGIN_DEVELOPMENT.md).

[Installation, updates, and removal](docs/INSTALL.md) ·
[Session setup and renderer options](docs/SESSION_STARTUP.md)

## Edit the shell

The shell's UI is editable Flutter code. With the development tools installed,
change a widget, save, and watch your desktop update while your Wayland apps
keep running. Try to remember what you were supposed to be working on.

The Flutter 3.47.5 generation ships only the release engine. The optional
`denial-ui-development` package is paused for this generation; its source
tooling remains available for an explicitly requested future development
engine refresh.

When a compatible development package is published again, setup remains:

```sh
denialctl ui setup
```

Open the generated workspace's `dart_shell` directory in VSCodium for hot reload
on save. If an edit goes wrong, `denialctl ui restore` gets you back to the
packaged shell, even when Settings can't open.

[Live development guide](docs/UI_DEVELOPMENT.md) ·
[Custom shell framework](docs/CUSTOM_SHELLS.md)

## Under the hood

Rust and Smithay handle Wayland, input, and displays. Flutter draws the shell
and application windows together. Yes, that Flutter. It got promoted.

[Explore the architecture](docs/architecture.md) ·
[Build from source](docs/BUILDING.md)

## Why Denial

**Denial** is an English word. The name contains **Denia**, followed by one
last letter.

It is a quiet reference to Denia from *Wuthering Waves*. Her story never gives
a simple answer to what she originally was, and that uncertainty is important.
What is clear is that others treated her as an asset: something selected,
shaped, and assigned a purpose that was not her own. She was meant to remain a
vessel. Instead, by observing people and learning to live among them, she grew
a heart and gained the ability to choose what she would become.

Her story reflects Denial's central idea: what something was made to be does
not have to determine what it can become.

## Made through dialogue

Denial was conceived, architected, directed, and tested by Doctor Logix, and
developed in continuous collaboration with AI models, mostly Sol 6.1 and
Opus 5.5. Its initial implementation was generated through that dialogue.

Doctor Logix made the design and technical decisions, tested the results on
real hardware, and sent the work back when it wasn't right. The models
investigated problems, proposed solutions, and wrote the code.

Authorship is more than typing source code.

## Documentation

[All guides](docs/README.md) · [Control and recovery](docs/DENIALCTL.md) ·
[Screenshots and screen sharing](docs/SCREEN_CAPTURE.md)

[Changelog](CHANGELOG.md) · [Contributing](CONTRIBUTING.md) ·
[Security](SECURITY.md)

## License

Denial's original source code is licensed under
[GPL-3.0-or-later](LICENSE). Bundled third-party components and media retain
their own licenses and attribution notices.
-->
