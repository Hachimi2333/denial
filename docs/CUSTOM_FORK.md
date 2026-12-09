# Custom Fork Reference (`Denial-Hachimi2333`)

This document describes the repository layout, build architecture, prebuilt
Flutter engine reuse, local `.deb` packaging, and upstream synchronization
workflow for [`Hachimi2333/denial`](https://github.com/Hachimi2333/denial), a
personal fork of [`denialwm/denial`](https://github.com/denialwm/denial).

Upstream Denial documentation remains under [`docs/`](README.md) (notably
[`architecture.md`](architecture.md), [`BUILDING.md`](BUILDING.md),
[`SESSION_STARTUP.md`](SESSION_STARTUP.md), and
[`PLUGIN_DEVELOPMENT.md`](PLUGIN_DEVELOPMENT.md)). Where this document differs
from upstream guides, this document governs the `custom` branch of this fork.

---

## 1. Fork goals and naming

- **Purpose**: Maintain a daily-driver personal customization of Denial with
  targeted bug fixes and ergonomics improvements while staying easy to rebase
  or merge with upstream `denialwm/denial`.
- **Display-manager session name**: **`Denial-Hachimi2333`**
  (`/usr/share/wayland-sessions/denial.desktop`, `Name=Denial-Hachimi2333`).
- **Desktop identity**: `DesktopNames=Denial` is intentionally preserved so
  `xdg-desktop-portal` routing (`denial-portals.conf`), `xdg-desktop-portal-wlr`
  configuration (`/etc/xdg/xdg-desktop-portal-wlr/Denial`), systemd user units
  (`denial-session.target`, `denial-portal.service`,
  `denial-polkit-agent.service`), and `OnlyShowIn=Denial;` autostart entries
  work identically to upstream.
- **No unnecessary edits to upstream packaging metadata**:
  `packaging/arch/denial.desktop` is kept unmodified in Git so upstream merges
  stay conflict-free; `tools/denial-custom deb` rewrites `Name=Denial` to
  `Name=${DENIAL_CUSTOM_SESSION_NAME:-Denial-Hachimi2333}` during staging.

---

## 2. Branch and remote topology

| Branch / Remote | Role |
| --- | --- |
| `custom` (default branch on `origin`) | Personal development branch containing `vendor/` subtrees, `tools/denial-custom`, fork docs, and all personal patches. |
| `main` | Clean, unmodified mirror of `upstream/main` (`denialwm/denial`). Never develop directly on `main`. |
| `origin` | `https://github.com/Hachimi2333/denial.git` (personal fork). |
| `upstream` | `https://github.com/denialwm/denial.git` (upstream Denial). |
| `upstream-apps` | `https://github.com/denialwm/denial-apps.git` (upstream Settings / Polkit / Plugin Manager). |
| `upstream-gpui` | `https://github.com/denialwm/gpui-touch.git` (upstream GPUI Linux/touch fork). |
| `upstream-plugins` | `https://github.com/denialwm/denial-plugins.git` (upstream official plugin collection, source of `plugins/denial_taskbar/`). |

---

## 3. Vendored monorepo layout (`vendor/`)

Upstream Denial keeps `denial-apps` and `gpui-touch` in separate repositories
pinned by `settings/SOURCE_LOCK.json`. To allow editing Settings, Welcome,
Polkit, and `denial-plugins` directly inside this fork without maintaining
additional forked repositories, both trees are vendored in-tree on `custom`:

```text
vendor/
├── denial-apps/    # git subtree (--squash) from denialwm/denial-apps
└── gpui-touch/     # git subtree (--squash) from denialwm/gpui-touch
plugins/
└── denial_taskbar/ # git subtree (--squash) split of plugins/denial_taskbar from denialwm/denial-plugins
```

Why both sit directly under `vendor/`:

- `vendor/denial-apps/apps/settings/Cargo.toml` references GPUI via the
  relative path `../../../gpui-touch/crates/gpui`, so `denial-apps/` and
  `gpui-touch/` must be siblings.
- `tools/denial-settings build` natively accepts
  `DENIAL_SETTINGS_SOURCE_ROOT="$ROOT/vendor"` and compiles `settings`,
  `polkit`, and `denial-plugins` directly from disk.
- Cargo and `rust-analyzer` resolve workspace paths directly inside the checkout
  with no symlinks or external clones required.

### Avoiding repository bloat for `vendor/gpui-touch/`

`denialwm/gpui-touch` is a fork of Zed whose full Git history exceeds 400 MB.
Do **not** run a full `git fetch upstream-gpui` or a direct
`git fetch --depth=1` inside the main `denial` repository (a shallow fetch into
the main repo would write `.git/shallow` and convert the whole repository into a
shallow clone).

Instead, `vendor/gpui-touch/` is imported and updated via a non-shallow
single-tree snapshot:

1. Shallow-fetch (`--depth 1`) the target commit from `gpui-touch` into an
   isolated temporary directory.
2. Create a single parentless commit pointing to that commit's tree via
   `git commit-tree "${rev}^{tree}"`.
3. Fetch that single non-shallow commit into the main `denial` repository and
   merge it with `git subtree merge --prefix=vendor/gpui-touch FETCH_HEAD --squash`.

This keeps `.git` compact (~72 MB total including Denial, `denial-apps`, and
`gpui-touch`), preserves standard non-shallow Git behavior, and retains 3-way
merge support for future upstream updates. `tools/denial-custom sync-upstream`
automates this procedure whenever `settings/SOURCE_LOCK.json` advances.

### Subtree sync for `plugins/denial_taskbar/`

`plugins/denial_taskbar/` is imported directly from the `plugins/denial_taskbar`
subdirectory of [`denialwm/denial-plugins`](https://github.com/denialwm/denial-plugins)
via `git subtree split --prefix=plugins/denial_taskbar` in an isolated temporary
clone, followed by `git subtree add`/`merge --prefix=plugins/denial_taskbar --squash`.
This keeps it in its native built-in plugin path (`plugins/denial_taskbar/`),
avoids pulling unrelated external plugins into the tree, and preserves full
3-way merge history for local fork patches (`tools/denial-custom sync-taskbar`
or `tools/denial-custom sync-upstream`).

---

## 4. Prebuilt Flutter Engine and compiler kit reuse

Upstream Denial uses a custom Impeller-only ("Slimpeller") Flutter Engine fork
plus matching Dart/Flutter AOT compilers (`gen_snapshot`, `platform_strong.dill`,
custom `sky_engine`, `impellerc`, `font-subset`, `const_finder`). Building the
engine from source requires Chromium `depot_tools`, ~40 GB of synced engine
sources, and hours of C++ compilation.

Because this fork only modifies Denial's Rust compositor, Flutter shell, and
Settings (not the C++ Flutter/Skia engine), `tools/denial-custom setup-kit`
reuses the officially published Debian/Ubuntu artifacts from
`https://packages.denialwm.org/apt/` (`noble`, `amd64`):

1. **Cryptographic verification chain**:
   - Downloads `https://packages.denialwm.org/denial-repo-key.asc` and verifies
     that it contains exactly one OpenPGP key with fingerprint
     `AE4108FA5E91E26BE0EE331E0F5B3AD16E023091`.
   - Verifies the GPG signature on `dists/noble/InRelease` in an isolated
     temporary `GNUPGHOME`.
   - Verifies the SHA-256 of `main/binary-amd64/Packages` against the signed
     `InRelease`.
   - Downloads `denial-flutter-engine_<ver>_amd64.deb` (~5.1 MB) and
     `denial-plugin-manager_<ver>_amd64.deb` (~93 MB) and verifies both `.deb`
     SHA-256 checksums against `Packages`.
   - Verifies that the extracted `libflutter_engine.so` SHA-256 matches
     `prebuilt/flutter-engine/linux-x64-release/libflutter_engine.so.sha256`
     byte-for-byte before staging it to
     `prebuilt/flutter-engine/linux-x64-release/libflutter_engine.so`
     (gitignored).
2. **Writable local compiler kit layout (`~/.cache/denial/prebuilt-kit/`)**:
   - `dart-sdk/` — engine-matched Dart SDK (3.13.4) extracted from
     `denial-plugin-manager`.
   - `kit/` — writable copy of `plugin-build-kit/` with three symlinks wired so
     both `flutter assemble` and upstream `tools/prepare-denial-plugin-kit` work
     unmodified:
     - `kit/flutter/bin/cache/dart-sdk` → `~/.cache/denial/prebuilt-kit/dart-sdk`
     - `kit/engine/out/denial_host_release/dart-sdk` → `~/.cache/denial/prebuilt-kit/dart-sdk`
     - `kit/engine/out/denial_host_release/gen/dart-pkg/sky_engine` → `kit/flutter/bin/cache/pkg/sky_engine`
   - `kit/flutter/bin/flutter` automatically compiles `flutter_tools.snapshot`
     on first use and invokes `flutter_tools` with
     `--local-engine-src-path`, `--local-engine=denial_host_release`, and
     `--local-engine-host=denial_host_release`.
3. **Engine package decoupling**:
   - The official `denial-flutter-engine` `.deb` is installed once on the system
     and provides `denial-flutter-engine-abi (= 3.47.5.denial3)`.
   - Locally built `denial` `.deb` packages depend on
     `denial-flutter-engine-abi (= <abi>)` rather than pinning an exact
     `denial-flutter-engine (= <version>)`, so iterating on `denial` never
     requires rebuilding or reinstalling the engine package.

### When upstream advances `prebuilt/flutter-engine/SOURCE_LOCK.json`

If `tools/denial-custom sync-upstream` pulls an upstream Denial commit whose
`libflutter_engine.so.sha256` is newer than what `packages.denialwm.org` has
published yet, `tools/denial-custom setup-kit` will fail loudly with a checksum
mismatch. Do not forge checksums or bypass verification; either wait for the
matching official release on `packages.denialwm.org` or explicitly build the
engine from source per [`BUILDING.md`](BUILDING.md).

---

## 5. Self-hosting workflow (`tools/denial-custom`)

[`tools/denial-custom`](../tools/denial-custom) is the unified entry point for
developing Denial while running inside Denial:

| Command | Purpose |
| --- | --- |
| `tools/denial-custom setup-kit` | Download, GPG-verify, and extract the official prebuilt Flutter engine and compiler kit into `~/.cache/denial/prebuilt-kit/`, and stage `libflutter_engine.so`. |
| `tools/denial-custom build [--all\|--compositor\|--shell\|--settings\|--kit] [--release-lto]` | Incrementally compile selected components using `nproc - 4` jobs, `lld` (`-fuse-ld=lld`), and fast incremental release settings (`lto=false`, `codegen-units=8`) by default. Pass `--release-lto` for full thin-LTO optimization. |
| `tools/denial-custom deb [--fast\|--xz\|--none]` | Stage and pack `denial_<ver>_amd64.deb` and `denial-plugin-manager_<ver>_amd64.deb` with `Name=Denial-Hachimi2333`, host `glibc` dependency, and `denial-flutter-engine-abi` coupling. Defaults to `-Zzstd -z1` (~1–2 s). Retains every built `.deb` in `~/.cache/denial/hachimi2333-debs/` and updates `latest-*.deb` symlinks. |
| `tools/denial-custom install` | Install the latest local `.deb` packages (plus the cached official `denial-flutter-engine` `.deb` if absent) via `sudo apt install -y --allow-downgrades`. Because `dpkg` replaces ELF files atomically via `rename()`, installing while running inside Denial does not crash the active compositor. |
| `tools/denial-custom reload-shell` | Verifies that all threads of the user's running `deniald` block `SIGUSR1`, then sends `SIGUSR1` to reload `/usr/lib/denial/flutter` in-process without logging out or closing any Wayland/X11 windows. |
| `tools/denial-custom rollback [VERSION]` | List retained `.deb` versions under `~/.cache/denial/hachimi2333-debs/` or roll back to a known-good version via `sudo apt install --allow-downgrades`. |
| `tools/denial-custom sync-upstream` | Requires a clean `custom` working tree. Fast-forwards local `main` to `upstream/main`, merges `main` into `custom`, subtree-syncs `vendor/denial-apps/` and `vendor/gpui-touch/` whenever `settings/SOURCE_LOCK.json` moves, and subtree-syncs `plugins/denial_taskbar/` from `upstream-plugins`. |
| `tools/denial-custom sync-taskbar [REF]` | Subtree-syncs only `plugins/denial_taskbar/` from `upstream-plugins` (`main` by default). |
| `tools/denial-custom check` | Verifies `/usr/share/wayland-sessions/denial.desktop` (`Name=Denial-Hachimi2333`, `DesktopNames=Denial`), installed `libflutter_engine.so` SHA-256, all installed executables, and runs `/usr/bin/denial-session --check`. |

### Activation boundaries after `tools/denial-custom install`

- **Flutter shell (`dart_shell/`, `packages/`, `plugins/`)**: run
  `tools/denial-custom reload-shell` — updates live in-process with zero window
  loss (if the new shell fails to boot, `deniald` restarts the fallback shell).
- **Settings / Welcome / Polkit / Plugin Manager (`vendor/denial-apps/`,
  `vendor/gpui-touch/`)**: takes effect the next time Settings / Polkit /
  `denial-plugins` starts; no logout required.
- **Rust compositor (`compositor/`)**: takes effect on the next login to
  `Denial-Hachimi2333`. If a broken compositor prevents login, switch to a TTY
  (`Ctrl+Alt+F3`) or log into the fallback `Ubuntu` GDM session and run
  `tools/denial-custom rollback <VERSION>`.

### Version scheme and packaging notes

- Local `.deb` versions follow
  `<engine_base>+hachimi2333.<YYYYMMDDHHMMSS>.g<short_sha>[.dirty]-1` so every
  build sorts strictly newer than both the official base release and the
  previous local build.
- Because Ubuntu 26.04 ships `glibc 2.43` (newer than upstream's Ubuntu 24.04
  `GLIBC_2.39` baseline), `tools/denial-custom deb` detects the host glibc
  version dynamically via `ldd --version` and records `libc6 (>= <host_glibc>)`.
- `tools/denial-custom build --kit` invokes upstream
  `tools/prepare-denial-plugin-kit` against the prebuilt kit so
  `denial-plugin-manager` carries a freshly fingerprinted `kit.json` and
  `.denial-ui-source.json` matching the locally edited `packages/` and
  `plugins/`.

---

## 6. Target workstation and toolchain baseline

Current development host:

- **OS**: Ubuntu 26.04.1 LTS (Resolute Raccoon), `x86_64`, `glibc 2.43`
- **Shell & Display Manager**: `bash`, `gdm3`
- **GPU**: NVIDIA GeForce RTX 5060 Laptop GPU (`nvidia_drm.modeset=Y`,
  `fbdev=Y`, `/dev/dri/card1` selected automatically by `denial-session`)

### Required toolchains and packages

1. **Rust toolchain** (via `rustup`, matching `rust-toolchain.toml`):
   - `rustc` + `cargo` `1.98.0` with `clippy`, `rustfmt`, `rust-analyzer`
2. **Ubuntu `apt` build and runtime packages**:
   ```bash
   sudo apt update && sudo apt install -y \
     build-essential curl lld \
     libfontconfig-dev libglib2.0-dev libudev-dev libinput-dev libseat-dev \
     libgbm-dev libegl-dev libgles-dev libdrm-dev libwayland-dev \
     libxkbcommon-dev libxkbcommon-x11-dev libxcb1-dev libpulse-dev \
     libpam0g-dev libpolkit-agent-1-dev libpolkit-gobject-1-dev libvulkan-dev \
     libseat1 libpolkit-agent-1-0 xserver-xorg-core \
     xdg-desktop-portal-wlr ddcutil
   ```
   *(Standard desktop utilities also used: `git`, `pkg-config`, `jq`, `rsync`,
   `dpkg-deb`, `zstd`, `gpg`, `xwayland`, `rtkit`, `zenity`,
   `xdg-desktop-portal-gtk`, `fonts-noto-cjk`.)*
3. **Prebuilt Flutter / Dart / Engine kit**:
   - Provisioned automatically into `~/.cache/denial/prebuilt-kit/` by
     `tools/denial-custom setup-kit`.

---

## 7. Routine validation commands

```bash
# Rust compositor, embedder bindings, and portal tests (uses lld)
RUSTFLAGS="-C link-arg=-fuse-ld=lld" tools/denial-pc compositor-test

# Dart SDK static analysis and tests (using the engine-matched Dart SDK)
(cd packages/denial_sdk \
  && "$HOME/.cache/denial/prebuilt-kit/dart-sdk/bin/dart" analyze --fatal-infos \
  && "$HOME/.cache/denial/prebuilt-kit/dart-sdk/bin/dart" test)

# Installed session, binary, engine hash, and DRM auto-detection check
tools/denial-custom check
```

Do **not** run `flutter test` directly inside `dart_shell/`: Denial's custom
Impeller engine requires a lock-matched debug `flutter_tester` binary, which is
not part of the release prebuilt kit.
