# Working on Denial (`Hachimi2333/denial` Fork)

This repository is Hachimi2333's personal fork of Denial (`denialwm/denial`), a
Flutter-native Wayland compositor (Rust/Smithay compositor + embedded
Impeller/Slimpeller Flutter shell + GPUI Settings/Polkit/Plugin Manager).

**Required reading before making build, packaging, vendoring, or sync changes:**
- [docs/CUSTOM_FORK.md](docs/CUSTOM_FORK.md) — authoritative reference for this
  fork's branch layout, `vendor/` subtrees, prebuilt Flutter engine reuse,
  `tools/denial-custom` `.deb` workflow, and Ubuntu workstation baseline.
- [README.md](README.md) and [docs/architecture.md](docs/architecture.md) —
  compositor and shell architecture.
- [docs/BUILDING.md](docs/BUILDING.md) — upstream build reference (only needed
  if explicitly asked to build the Flutter/Skia C++ engine from source).
- [docs/PLUGIN_DEVELOPMENT.md](docs/PLUGIN_DEVELOPMENT.md) and
  [docs/PLUGIN_SYSTEM.md](docs/PLUGIN_SYSTEM.md) — read `PLUGIN_SYSTEM.md`
  before changing the plugin system; it is a design contract, not authorization
  to implement or deploy it.

## Repository and Git workflow

- **Branches**: All personal work lands on **`custom`** (the default branch on
  `origin`). `main` is strictly an unmodified mirror of `upstream/main`
  (`denialwm/denial`); never develop on `main` or `dev`.
- **Vendored subtrees (`vendor/`, `plugins/denial_taskbar/`)**: Unlike upstream,
  `vendor/denial-apps/` (Settings, Welcome, Polkit agent, `denial-plugins`),
  `vendor/gpui-touch/` (GPUI toolkit), and `plugins/denial_taskbar/` (split from
  `denialwm/denial-plugins`) live directly inside this repository as
  `git subtree --squash` directories. Edit Settings/Polkit/Plugin Manager
  directly under `vendor/denial-apps/`.
- **Upstream sync**: Use `tools/denial-custom sync-upstream` to fast-forward
  `main`, merge into `custom`, and subtree-sync `vendor/denial-apps/`,
  `vendor/gpui-touch/`, and `plugins/denial_taskbar/` (or `tools/denial-custom
  sync-taskbar` for the taskbar alone). Never run `git fetch --depth=1` directly
  inside the main repository (that converts the whole repo to shallow;
  `tools/denial-custom` uses an isolated temp repo + `git commit-tree` snapshot
  to keep `denial` non-shallow).
- **Git identity**: Use the local/global Git identity (`Hachimi2333`); never use
  upstream's `Doctor Logix` author metadata.
- **Keep upstream packaging metadata clean**: Do not edit
  `packaging/arch/denial.desktop` just to change the session display name;
  `tools/denial-custom deb` stamps `Name=Denial-Hachimi2333` during staging
  while keeping `DesktopNames=Denial`.
- **Sandbox boundary**: Run `gh`, `tools/denial-custom`, `tools/denial-pc`,
  networked Git commands, and `/proc/PID/*` checks outside any restricted
  sandbox so credential, network, or process checks are authoritative.

## Build, packaging, and activation workflow

This workstation runs **Ubuntu 26.04.1 LTS (x86_64)** with `bash`, **GDM3**,
and an NVIDIA RTX 5060 Laptop GPU (`/dev/dri/card1`).

- **Use `tools/denial-custom` as the default workflow**:
  - `tools/denial-custom setup-kit` — download, GPG-verify, and unpack the
    official signed `denial-flutter-engine` and `denial-plugin-manager` build
    kit into `~/.cache/denial/prebuilt-kit/`, staging `libflutter_engine.so`
    into `prebuilt/flutter-engine/linux-x64-release/` (gitignored).
  - `tools/denial-custom build [--all|--compositor|--shell|--settings|--kit]` —
    incrementally build selected components with `nproc - 4` jobs and `lld`.
  - `tools/denial-custom deb` — build fast (`-Zzstd -z1`) `denial` and
    `denial-plugin-manager` `.deb` packages into
    `~/.cache/denial/hachimi2333-debs/`, retaining older versions for rollback.
  - `tools/denial-custom install` — atomically install the latest `.deb`
    packages via `sudo apt install --allow-downgrades`.
  - `tools/denial-custom reload-shell` — send `SIGUSR1` (after checking thread
    signal masks) to reload the Flutter shell in-process without logging out.
  - `tools/denial-custom rollback [VERSION]` — list or reinstall retained `.deb`
    packages.
  - `tools/denial-custom check` — validate installed binaries, engine SHA-256,
    `/usr/share/wayland-sessions/denial.desktop`, and `denial-session --check`.
- **Prebuilt Flutter engine policy**: Reuse the official verified engine and
  compiler kit by default. Do **not** clone `depot_tools`, sync Flutter/Skia
  source forks, or run `tools/denial-pc build`/`bundle`/`refresh` or
  `tools/denial-flutter-engine` unless the user explicitly asks to modify or
  rebuild the C++ Flutter engine.
- **CPU headroom**: Leave 4 logical CPUs free (`nproc - 4`) during compilation
  so the live desktop stays responsive.
- **Activation boundaries**:
  - Flutter shell changes (`dart_shell/`, `packages/`, `plugins/`): build
    `--shell --kit`, pack & install `.deb`, then run
    `tools/denial-custom reload-shell` (no logout needed).
  - Settings / Polkit / Plugin Manager changes (`vendor/denial-apps/`): build
    `--settings`, pack & install `.deb`, then reopen the app (no logout needed).
  - Rust compositor changes (`compositor/`): build `--compositor`, pack &
    install `.deb`, then wait for the user to log out and log back into
    `Denial-Hachimi2333`.

## Testing and verification

- **Routine validation**:
  - Rust compositor, embedder bindings, and portal:
    `RUSTFLAGS="-C link-arg=-fuse-ld=lld" tools/denial-pc compositor-test`
  - Dart SDK (`packages/denial_sdk`): run `analyze --fatal-infos` and `test`
    with `~/.cache/denial/prebuilt-kit/dart-sdk/bin/dart`.
  - Installed runtime sanity check: `tools/denial-custom check`.
- **Never run `flutter test` directly for `dart_shell`**: it requires a
  lock-matched debug engine (`flutter_tester`), which is excluded from the
  release prebuilt kit and only built when explicitly requested.

## Core safety and integrity rules

- **User-owned graphical session**: Never log out, stop user-session targets or
  the running compositor, restart `gdm`/`gdm3`, or reboot/power off the
  workstation unless the user explicitly asks for that exact action.
- **Never overwrite live-mapped libraries in place**: Truncating a
  `libflutter_engine.so` or ELF binary mapped by a running process can crash the
  live compositor. Always deploy via atomic `.deb` installation (`dpkg`/`apt`)
  or atomic `rename()`, and keep retained `.deb` backups intact.
- **Never forge metadata or bypass checks**: Never alter checksums,
  `SOURCE_LOCK.json`, or plugin-kit provenance metadata to pass verification. If
  an upstream engine lock moves ahead of `packages.denialwm.org`, stop and
  report it to the user.
- **Diagnostic integrity on failures**: If a built or installed candidate fails
  verification or fails to start, do not silently roll back on your own; report
  what is installed, what is running, and which rollback `.deb`s exist under
  `~/.cache/denial/hachimi2333-debs/`, and let the user direct the next step.
