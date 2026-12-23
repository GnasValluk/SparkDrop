<p align="center">
  <img src="app/assets/logo/logo_mark_256.png" width="96" alt="SparkDrop" />
</p>

<h1 align="center">SparkDrop</h1>

<p align="center"><strong>Private local-network sharing for files, chat and media</strong><br/>
Windows · Android · macOS · iOS · mutual TLS 1.3 · no account · no cloud</p>

<p align="center">
  <a href="https://github.com/GnasValluk/SparkDrop/actions/workflows/ci.yml"><img src="https://github.com/GnasValluk/SparkDrop/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="https://github.com/GnasValluk/SparkDrop/actions/workflows/apple.yml"><img src="https://github.com/GnasValluk/SparkDrop/actions/workflows/apple.yml/badge.svg" alt="Apple builds"></a>
  <a href="https://github.com/GnasValluk/SparkDrop/releases"><img src="https://img.shields.io/github/v/release/GnasValluk/SparkDrop?label=release" alt="Release"></a>
  <img src="https://img.shields.io/badge/license-Apache--2.0-FF6A1A" alt="Apache 2.0">
  <img src="https://img.shields.io/badge/protocol-v6-555555" alt="Protocol v6">
</p>

<p align="center">
  <a href="https://gnasvalluk.github.io/SparkDrop/"><strong>Landing page →</strong></a> ·
  <a href="#download">Download</a> ·
  <a href="#features">Features</a> ·
  <a href="#build-from-source">Build</a> ·
  <a href="#documentation">Docs</a>
</p>

---

## Download

Latest builds: [GitHub Releases](https://github.com/GnasValluk/SparkDrop/releases).

| Platform | File | Notes |
|---|---|---|
| Windows 10/11 x64 / ARM64 | `SparkDrop-0.5.5.exe` | Single file; setup on first launch; unsigned (SmartScreen → More info → Run anyway) |
| Android 7.0+ | `SparkDrop-0.5.5-android.apk` | ARMv7, ARM64, x86_64; debug-signed |
| macOS 11+ | `SparkDrop-0.5.5-macos.zip` | Universal; unsigned, right-click → Open |
| iOS Simulator | `SparkDrop-0.5.5-ios-simulator.zip` | `Runner.app` for Appetize.io / Xcode Simulator |

`SHA256SUMS.txt` is attached to every release.

## Features

- **LAN only:** mDNS + UDP multicast discovery; PIN/QR pairing with SAS confirmation; no relay server.
- **Local conversations:** text, photos, videos, voice notes and file attachments with delivery state, unread badges, notifications and SQLite history over mutual TLS 1.3.
- **Any link:** Wi-Fi, Ethernet, USB tethering, hotspot, Android Wi-Fi Direct and manual IP/QR through the same pinned-fingerprint handshake.
- **Smart routes:** peers advertise all addresses; SparkDrop measures them, recommends the fastest/stable path and fails over. Connection Center shows links and per-device routes.
- **Send first, pair later:** one-off transfers without pairing.
- **Large transfers:** paged manifests, small-file batching, adaptive streams, pause/resume/cancel, resume after network loss, multiple concurrent peers.
- **Verified received files:** Rust re-checks files on disk by size and mtime; removed/changed entries are struck through and disabled. Flutter never reads file bytes.
- **Watch & special frames:** compact swipeable shell for tiny, square, round and narrow/short screens.
- **Platform extras:** Windows tray, notifications, drag-and-drop, single instance; Android foreground service, SAF picker and publish to chosen folder or `Download/SparkDrop`; iOS saves to `Documents/SparkDrop`.
- **Diagnostics:** live throughput gauge, 60-second sparkline, link chips, loopback/link tests and per-device TLS tests (8/32/128 MiB).

## Platform support

| Platform | Status |
|---|---|
| Windows 10/11 x64 | Released 0.5.5 |
| Windows 11 ARM64 | Runs x64 build under emulation |
| Android 7.0+ (ARMv7, ARM64, x86_64) | Released 0.5.5; on-device run pending for this build |
| Wear OS / small frames | Widget-tested; physical watch testing pending |
| macOS 11+ (arm64, x86_64) | CI preview build; compile-verified, hardware testing pending |
| iOS 13+ Simulator | CI preview build; device signing pending |

Protocol **v6** · TCP `47200` · UDP discovery `47201` · mDNS `_sparkdrop._tcp.local.`

## Architecture

```
Flutter (UI) ──flutter_rust_bridge── Rust core
                                      ├─ proto    frame / manifest
                                      ├─ net      discovery / TLS
                                      ├─ engine   chunk / resume / hash
                                      ├─ store    SQLite
                                      ├─ node     runtime + JSON API
                                      ├─ bridge   cdylib / staticlib
                                      └─ cli      nettest / harness
```

**Invariant:** Flutter never reads or writes file content; only paths and file descriptors cross FFI.

## Build from source

Requirements: Flutter ≥ 3.41 (Dart ≥ 3.11), Rust ≥ 1.85, Visual Studio Build Tools 2022 (Windows), Android SDK 36 + NDK 28.2.13676358, Xcode 16+ (Apple).

```powershell
# Windows
./scripts/setup.ps1     # toolchain check, pub get, cargo fetch
./scripts/check.ps1     # fmt, clippy, tests, analyze
./scripts/run.ps1       # run Windows app
./scripts/package-windows.ps1   # dist/SparkDrop-<version>.exe
```

```bash
# Rust
cd core
cargo fmt --all -- --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace -- --test-threads=1

# Flutter
cd app
flutter gen-l10n
flutter analyze
flutter test
flutter run -d windows
flutter build apk --debug
flutter build macos --release
flutter build ios --simulator --debug --no-codesign
```

See [`docs/windows.md`](docs/windows.md), [`docs/android.md`](docs/android.md) and [`docs/apple.md`](docs/apple.md) for platform details and limitations.

## Documentation

| Document | Contents |
|---|---|
| [`docs/protocol.md`](docs/protocol.md) | v6 wire protocol |
| [`docs/architecture.md`](docs/architecture.md) | Layers, data flow, FFI, ADRs |
| [`docs/ui-ux-plan.md`](docs/ui-ux-plan.md) | Design system, screens, accessibility |
| [`docs/brand.md`](docs/brand.md) | Logo, colors, safe area |
| [`docs/benchmarks.md`](docs/benchmarks.md) | Measured throughput and limits |
| [`CHANGELOG.md`](CHANGELOG.md) | Release history |

## Security & community

- [`SECURITY.md`](SECURITY.md) — private vulnerability reporting.
- [`CONTRIBUTING.md`](CONTRIBUTING.md) — branches, checks, commit style.
- [`CODE_OF_CONDUCT.md`](CODE_OF_CONDUCT.md) — Contributor Covenant 2.1.
- [Issues](https://github.com/GnasValluk/SparkDrop/issues/new/choose) · [Discussions](https://github.com/GnasValluk/SparkDrop/discussions).

## License

Apache License 2.0. See [`LICENSE`](LICENSE) and [`NOTICE`](NOTICE).
