<p align="center">
  <img src="app/assets/logo/logo_mark_256.png" width="96" alt="SparkDrop" />
</p>

<h1 align="center">SparkDrop</h1>

<p align="center"><strong>Fast, private file transfer over your local network</strong><br/>
Windows and Android · mutual TLS 1.3 · no account · no size limit.</p>

<p align="center">
  <a href="https://github.com/GnasValluk/SparkDrop/releases"><img src="https://img.shields.io/github/v/release/GnasValluk/SparkDrop?label=release" alt="Release"></a>
  <img src="https://img.shields.io/badge/license-Apache--2.0-FF6A1A" alt="Apache 2.0">
  <img src="https://img.shields.io/badge/protocol-v5-555555" alt="Protocol v5">
</p>

---

## Download

The latest builds are published on [GitHub Releases](https://github.com/GnasValluk/SparkDrop/releases).

| Platform | File | Notes |
|---|---|---|
| Windows 10/11 x64 | `SparkDrop-0.1.2.exe` | Single file, runs directly; shows setup on first launch |
| Windows 11 ARM64 | `SparkDrop-0.1.2.exe` | Runs the x64 build under Windows 11 emulation |
| Android 7.0+ | `SparkDrop-0.1.2-android.apk` | ARMv7, ARM64 and x86_64; debug-signed |

- **Windows:** run the `.exe`; running a newer release upgrades the installed copy. Close SparkDrop first so the launcher can replace the installed files. The build is unsigned, so SmartScreen may warn on first launch — choose **More info → Run anyway**.
- **Android:** allow installs from unknown sources, open the APK and grant notification permission.
- The APK targets `armeabi-v7a`, `arm64-v8a` and `x86_64`. Flutter does not provide an x86 32-bit engine.
- `SHA256SUMS.txt` is attached to each release for integrity checks.

## Features

- **Local network only:** mDNS and UDP multicast discovery, PIN/QR pairing with SAS confirmation, no relay server.
- **Send first, pair later:** devices on the same network can receive a one-off transfer after accepting the prompt, without pairing first.
- **Secure by default:** mutual TLS 1.3, pinned fingerprints, and changed fingerprints are rejected before the PIN check.
- **Built for large transfers:** paged manifests, small-file batching, adaptive streams, resume after network loss, pause, resume and cancel.
- **Windows:** system tray, notifications, drag and drop, diagnostics, single instance, first-run setup for language, theme, install folder and desktop shortcut.
- **Android:** foreground service, multicast lock, SAF picker, app-private receive folder.
- **Quick send:** pick files or folders, or paste one or more paths.
- **Maintenance:** reset the app or uninstall it from Settings.

## Platform support

| Platform | Status |
|---|---|
| Windows 10/11 x64 | Released 0.1.2 |
| Windows 11 ARM64 | Runs the x64 build under emulation |
| Android 7.0+ (ARMv7, ARM64, x86_64) | Released 0.1.2, tested on an emulator |
| macOS / iOS | Deferred |
| Protocol | v5 · TCP `47200` · UDP discovery `47201` |

APIs and the wire protocol may change before 1.0.

## Architecture

```
Flutter (UI)  ──flutter_rust_bridge──  Rust core
                                        ├─ proto    frame / manifest
                                        ├─ net      discovery / TLS
                                        ├─ engine   chunk / resume / hash
                                        ├─ store    SQLite
                                        ├─ node     runtime + JSON API
                                        ├─ bridge   cdylib for FFI
                                        └─ cli      nettest / harness
```

**Invariant:** Flutter never reads or writes file content. Only paths and file descriptors cross the FFI boundary.

## Repository layout

```
SparkDrop/
├─ app/                  Flutter (Windows, Android; macOS/iOS on hold)
│  ├─ lib/core/          theme, tokens, state, bridge, widgets
│  ├─ lib/features/      onboarding, home, send, transfers, history, devices, settings
│  ├─ lib/l10n/          vi + en
│  └─ assets/logo/       brand mark, platform icons, animation
├─ core/                 Cargo workspace
│  └─ crates/            proto · net · engine · store · node · bridge · api · cli
├─ docs/                 protocol · architecture · android · windows · brand · benchmarks
├─ tools/                bench, fuzz
├─ scripts/              setup / check / run / package-windows
│  └─ windows/           launcher source for the single-file .exe
└─ .github/workflows/    CI
```

## Getting started

### Requirements

| Tool | Version | Scope |
|---|---|---|
| Flutter | ≥ 3.41 (Dart ≥ 3.11) | All targets |
| Rust | stable ≥ 1.85 | All targets |
| Visual Studio Build Tools | 2022 + Desktop C++ | Windows desktop |
| Android SDK | API 36 + Build Tools 36 | Android |
| Android NDK | 28.2.13676358 | Android (pinned by Flutter) |
| `cargo-ndk` | 4.x | Android (`cargo install cargo-ndk --locked`) |
| Xcode | 16+ | iOS/macOS (macOS only) |

### Setup

```powershell
# Windows (PowerShell)
./scripts/setup.ps1      # check toolchain, pub get, cargo fetch
./scripts/check.ps1      # fmt + clippy + test + flutter analyze + test
./scripts/run.ps1        # run the Windows app
```

```bash
# macOS / Linux
make setup
make check
make run
```

### Common commands

```bash
# Rust
cd core
cargo test --workspace -- --test-threads=1
cargo clippy --workspace --all-targets -- -D warnings
cargo fmt --all -- --check

# Flutter
cd app
flutter analyze
flutter test
flutter run -d windows
flutter gen-l10n

# Android (Gradle invokes cargo ndk)
rustup target add armv7-linux-androideabi aarch64-linux-android x86_64-linux-android
flutter build apk --debug
flutter run -d <device-id>
```

## Windows single-file build

```powershell
./scripts/package-windows.ps1
```

The script builds the Rust bridge and the Flutter release app, then embeds the
bundle in a single launcher at `dist/SparkDrop-<version>.exe`. On first run the
launcher extracts to `%LOCALAPPDATA%\SparkDrop\app` and opens the setup screen
(language, theme, install folder, desktop shortcut) before starting the app.
Packaging details and limitations: [`docs/windows.md`](docs/windows.md).

## Command-line tools

```bash
# Throughput between two machines
cargo run -p sparkdrop-cli -- nettest --server
cargo run -p sparkdrop-cli -- nettest --client 192.168.1.20:47200 --seconds 10

# Receive, then send to the printed fingerprint
cargo run -p sparkdrop-cli -- receive --out ./received --identity ./recv-id.bin
cargo run -p sparkdrop-cli -- send 192.168.1.20:47200 ./photos \
  --fingerprint <64-hex> --identity ./send-id.bin --streams 4

# Pairing and discovery
cargo run -p sparkdrop-cli -- pair --listen --port 47200 --identity ./recv-id.bin
cargo run -p sparkdrop-cli -- pair 192.168.1.20:47200 --pin 123456
cargo run -p sparkdrop-cli -- discover --seconds 5
```

- `send` accepts files and folders; folders keep their name under the destination.
- Files under 256 KiB are batched into 4 MiB groups; larger files use 4 MiB chunks on desktop and 2 MiB on mobile, up to 64 MiB per frame.
- Name conflicts rename by default (`name (1).ext`); use `--overwrite`, `--skip` or `--skip-identical` to change that.
- Interrupted transfers resume from a journal under `<receive-dir>/.sparkdrop-state/`; pass `--resume <session>` to continue. `SessionCommand` pauses, resumes or cancels a transfer.
- Identity and the trust database live in `%APPDATA%\SparkDrop` (Windows), `~/Library/Application Support/SparkDrop` (macOS) and `~/.local/share/sparkdrop` (Linux).
- `pair` advertises over mDNS and UDP multicast. QR payloads carry host, port, fingerprint and a single-use 32-byte token; a changed fingerprint is rejected before the PIN check.

## Documentation

| Document | Contents |
|---|---|
| [`docs/ui-ux-plan.md`](docs/ui-ux-plan.md) | Design system, motion, screens, accessibility |
| [`docs/brand.md`](docs/brand.md) | Logo, colors, safe area |
| [`docs/protocol.md`](docs/protocol.md) | Version 5 wire protocol |
| [`docs/architecture.md`](docs/architecture.md) | Layers, data flow, FFI, ADRs |
| [`docs/android.md`](docs/android.md) | Android build, foreground service, SAF, limits |
| [`docs/windows.md`](docs/windows.md) | Single-file packaging, first run, single instance |
| [`docs/benchmarks.md`](docs/benchmarks.md) | Measured throughput and limits |

## Security

See [`SECURITY.md`](SECURITY.md). Report vulnerabilities through a private channel; do not open a public issue.

## License

Apache License 2.0. See [`LICENSE`](LICENSE).
