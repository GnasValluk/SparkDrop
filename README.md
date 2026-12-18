<p align="center">
  <img src="app/assets/logo/logo_mark_256.png" width="96" alt="SparkDrop" />
</p>

<h1 align="center">SparkDrop</h1>

<p align="center"><strong>Fast, private local-network space for files, chat and media</strong><br/>
Windows · Android · macOS · iOS · mutual TLS 1.3 · no account · no cloud.</p>

<p align="center">
  <a href="https://github.com/GnasValluk/SparkDrop/actions/workflows/ci.yml"><img src="https://github.com/GnasValluk/SparkDrop/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="https://github.com/GnasValluk/SparkDrop/actions/workflows/apple.yml"><img src="https://github.com/GnasValluk/SparkDrop/actions/workflows/apple.yml/badge.svg" alt="Apple builds"></a>
  <a href="https://github.com/GnasValluk/SparkDrop/releases"><img src="https://img.shields.io/github/v/release/GnasValluk/SparkDrop?label=release" alt="Release"></a>
  <img src="https://img.shields.io/badge/license-Apache--2.0-FF6A1A" alt="Apache 2.0">
  <img src="https://img.shields.io/badge/protocol-v6-555555" alt="Protocol v6">
  <img src="https://img.shields.io/badge/platforms-Windows%20%7C%20Android%20%7C%20macOS%20%7C%20iOS-FF6A1A" alt="Platforms">
</p>

<p align="center">
  <a href="#download">Download</a> ·
  <a href="#features">Features</a> ·
  <a href="#try-the-ios-build-in-a-browser">Try iOS</a> ·
  <a href="#architecture">Architecture</a> ·
  <a href="#getting-started">Build</a> ·
  <a href="#documentation">Docs</a> ·
  <a href="#community">Community</a>
</p>

<p align="center">
  <a href="https://gnasvalluk.github.io/SparkDrop/"><strong>Landing page →</strong></a>
</p>

---

## Download

The latest builds are published on [GitHub Releases](https://github.com/GnasValluk/SparkDrop/releases).

| Platform | File | Notes |
|---|---|---|
| Windows 10/11 x64 | `SparkDrop-0.5.3.exe` | Single file, runs directly; shows setup on first launch |
| Windows 11 ARM64 | `SparkDrop-0.5.3.exe` | Runs the x64 build under Windows 11 emulation |
| Android 7.0+ | `SparkDrop-0.5.3-android.apk` | ARMv7, ARM64 and x86_64; debug-signed |
| macOS 11+ | `SparkDrop-0.5.3-macos.zip` | Universal (Apple Silicon + Intel), unsigned and not notarised |
| iOS Simulator | `SparkDrop-0.5.3-ios-simulator.zip` | `Runner.app` for Appetize.io and the Xcode Simulator |

- **Windows:** run the `.exe`; running a newer release upgrades the installed copy. Close SparkDrop first so the launcher can replace the installed files. The build is unsigned, so SmartScreen may warn on first launch — choose **More info → Run anyway**.
- **Android:** allow installs from unknown sources, open the APK and grant notification permission.
- **macOS:** unzip `SparkDrop.app`, move it to `/Applications` if you like, then right click → **Open** the first time. Gatekeeper warns because the build is not signed with a Developer ID; see [`docs/apple.md`](docs/apple.md).
- **iOS:** the published archive is a simulator build, not an IPA. Upload it to Appetize.io or install it in the Xcode Simulator. Device builds need an Apple Developer account and signing.
- The APK targets `armeabi-v7a`, `arm64-v8a` and `x86_64`. Flutter does not provide an x86 32-bit engine.
- `SHA256SUMS.txt` is attached to each release for integrity checks.

## Features

SparkDrop is more than a one-off file sender: it is a private sharing space
for the devices on your local network.

- **Local network only:** mDNS and UDP multicast discovery, PIN/QR pairing with SAS confirmation, no relay server.
- **Local conversations:** paired devices open a thread with text, photos, videos, voice notes and file attachments. Messages show sending, delivered and failed states with retry, unread badges on the device list, local notifications and SQLite-backed history stored on each device; they ride the control channel inside mutual TLS 1.3.
- **Verified received media:** the Media segment reads each completed receive from SQLite, asks Rust to re-check it on disk (size, mtime and content hash) and labels it intact, missing or modified. Opening a file is only offered while it is intact; Flutter never reads file bytes.
- **Six links, one flow:** Wi-Fi LAN, Ethernet, USB tethering, hotspot, Android ↔ Android Wi-Fi Direct and manual IP/QR. Every path uses the same TLS 1.3 mutual + pinned fingerprint handshake; manual IP and Wi-Fi Direct still require PIN/SAS when pairing.
- **Automatic route choice:** every peer advertises all known addresses; SparkDrop measures the routes, labels the recommended/fastest/most stable one with a plain-language reason, and fails over when a route drops.
- **Connection Center:** one screen for every local link, the routes and recommendation for each peer, pin/unpin a route, re-probe, send over a specific path, and open the OS network/hotspot panel.
- **Send first, pair later:** devices on the same network can receive a one-off transfer after accepting the prompt, without pairing first.
- **Secure by default:** mutual TLS 1.3, pinned fingerprints, and changed fingerprints are rejected before the PIN check.
- **Built for large transfers:** paged manifests, small-file batching, adaptive streams, resume after network loss, pause, resume and cancel.
- **Diagnostics that make sense:** a live combined throughput gauge for the whole node, a 60-second sparkline, live link chips (SSID, band, channel, adapter rate), a single-device local network test for loopback and each local link kind, and a per-device TLS link test with 8, 32 or 128 MiB payloads.
- **Send to several devices:** independent sessions to up to three peers on desktop (two on mobile), each with its own progress and cancel controls.
- **Smartwatches and special frames:** tiny, square, round and unusually narrow or short screens switch automatically to a dedicated watch shell with three swipeable pages, a compact icon strip, circular safe insets for round displays and a numeric-keypad pairing sheet. Normal phones, tablets and desktops keep the tab/rail shell.
- **Clear device state:** online and offline devices are separated, with an explicit status pill and last-seen time; sending and link tests are disabled while a device is offline.
- **Quick send:** pick files or folders, type paths in a dialog, or paste paths directly from the clipboard.
- **Windows:** system tray, notifications, drag and drop, diagnostics, single instance, first-run setup for language, theme, install folder and desktop shortcut.
- **Android:** foreground service, multicast lock, SAF picker, và xuất bản ghi nhận xong vào thư mục SAF đã chọn hoặc `Download/SparkDrop` với hàng đợi thử lại bền.
- **macOS:** the same desktop shell as Windows, with a universal app bundle and a Rust bridge built as a signed-at-link-time dylib.
- **iOS:** the same Flutter UI and Rust core, linked as a static library; receiving lands in `Documents/SparkDrop`, visible in the Files app.
- **Maintenance:** reset the app or uninstall it from Settings.

## Screenshots

| Desktop | Mobile |
|---|---|
| ![Home dashboard](docs/screenshots/desktop-home.png)<br/><sub>Home — device status, live work, recent devices and received files</sub> | ![Home dashboard on a phone](docs/screenshots/mobile-home.png)<br/><sub>Home — compact dashboard</sub> |
| ![Local conversation](docs/screenshots/desktop-conversations.png)<br/><sub>Devices — local conversation with delivery state, attachments and inline transfers</sub> | ![Conversation list on a phone](docs/screenshots/mobile-conversation-list.png)<br/><sub>Devices — full-width conversation list with unread badges</sub> |
| ![Received media checked on disk](docs/screenshots/desktop-media.png)<br/><sub>Media — received files verified on disk (intact, missing, modified)</sub> | ![Conversation thread on a phone](docs/screenshots/mobile-conversations.png)<br/><sub>Devices — chat bubbles and inline transfer progress</sub> |
| ![Connection Center](docs/screenshots/desktop-connection.png)<br/><sub>Connection Center — local links, measured routes and per-device recommendations</sub> | ![Received media on a phone](docs/screenshots/mobile-media.png)<br/><sub>Media — intact, missing and modified files</sub> |
| ![Settings](docs/screenshots/desktop-settings.png)<br/><sub>Settings — language, theme, motion and notifications</sub> | ![Pairing on a phone](docs/screenshots/mobile-pair.png)<br/><sub>Pairing — QR or six-digit PIN with SAS confirmation</sub> |

Watch and special-frame layouts (widget-tested; physical watch testing pending):

| Now | Devices | Settings | Wide special frame |
|---|---|---|---|
| <img src="docs/screenshots/watch-now.png" width="180" alt="Watch Now page"><br/><sub>Now — live transfer with pause and cancel</sub> | <img src="docs/screenshots/watch-devices.png" width="180" alt="Watch Devices page"><br/><sub>Devices — compact peer list</sub> | <img src="docs/screenshots/watch-settings.png" width="180" alt="Watch Settings page"><br/><sub>Settings — theme and language</sub> | <img src="docs/screenshots/watch-wide.png" width="220" alt="Wide special frame"><br/><sub>400×200 wide frame — icon strip on the leading edge</sub> |

The logo animation is rendered from the same vector painter used in the app:

<p align="center">
  <img src="docs/screenshots/logo-loop.webp" width="180" alt="SparkDrop logo loop" />
</p>

Three designed phases: [start](docs/screenshots/logo-start.webp) ·
[loop](docs/screenshots/logo-loop.webp) ·
[end](docs/screenshots/logo-end.webp).

## Try the iOS build in a browser

Every push to `main` (and every manual run of the **Apple builds** workflow)
produces an `ios-simulator-app` artifact — a zip that contains `Runner.app`.

1. Actions → **Apple builds** → the newest run → download `ios-simulator-app`.
2. Open <https://appetize.io/upload>, sign in, and upload the zip as-is.
3. Choose an iPhone profile and press **Play**.

A Windows machine is enough: the app runs in the browser, streamed from
Appetize's simulators. Discovery depends on the network Appetize exposes, so the
onboarding, layout and settings screens are the interesting parts. Full steps
and limitations: [`docs/apple.md`](docs/apple.md).

## UI/UX

SparkDrop keeps one visual language across every platform:

- **Device state:** paired devices carry a trusted tag and open a local chat
  thread with history, attachments and unread badges; unpaired devices show a
  gap tag plus inline pair and "Send files" actions (one-off transfers work
  without pairing). Online devices use a green status pill and a solid card;
  offline devices use a grey pill, dimmed avatar and a "last seen" line. The
  state is never carried by colour alone.
- **Verified media:** the Media segment lists received files from SQLite and asks
  Rust to re-check them on disk; each entry is marked intact, missing or
  modified, and opening is only offered while intact.
- **Navigation:** three tabs — SparkDrop (send/receive), Devices/Media and
  Settings — as a rail on wide windows and a bottom bar on compact windows and
  mobile; the Devices tab switches between conversations and received media
  without losing state, and both layouts share the same routes and keyboard
  focus order. The SparkDrop header greets the user by device name and time of
  day. Frames whose shortest side is 300 px or less, or narrow/short frames from
  380 px with a 2.5:1 aspect ratio, replace the tab shell with the watch shell:
  swipeable Now / Devices / Settings pages, a compact icon strip (moved to the
  leading edge on wide frames), circular insets on round displays and a
  keypad-based pairing sheet.
- **Routes:** device rows show one chip per known path with the measured speed
  and RTT; the recommended path carries a plain-language label. The Connection
  Center lists every local link and the routes to each peer.
- **Diagnostics:** the network screen reports total active throughput, peak,
  send/receive split and the online device list. Per-device tests live in a
  focused sheet so a long measurement does not block the rest of the screen.
- **Motion:** three levels — Full, Light and Off — persisted in preferences.
  Full runs list staggers and page fades; Light shortens them; Off creates no
  tickers at all and also honours the system reduced-motion flag.
- **Notices:** success, warning and error messages share one branded component
  with an icon, title, optional action and a close button. Errors remain until
  dismissed instead of disappearing after a few seconds.
- **Brand:** the mark is drawn as vectors at runtime, so it stays sharp from
  16 px to 1024 px, and the logo animation uses the three designed phases.

See [docs/ui-ux-plan.md](docs/ui-ux-plan.md) and [docs/brand.md](docs/brand.md).

## Platform support

| Platform | Status |
|---|---|
| Windows 10/11 x64 | Released 0.5.3 |
| Windows 11 ARM64 | Runs the x64 build under emulation |
| Android 7.0+ (ARMv7, ARM64, x86_64) | Released 0.5.3, tested on an emulator |
| Wear OS / small frames | Dedicated watch shell; widget-tested at 200×200, 200×400 and 400×200, physical watch testing pending |
| macOS 11+ (arm64, x86_64) | Preview build in CI and on releases; compile-verified, hardware testing pending |
| iOS 13+ Simulator | Preview build in CI and on releases; device signing pending |
| Protocol | v6 · TCP `47200` · UDP discovery `47201` |

APIs and the wire protocol may change before 1.0. The Apple previews are built
by GitHub Actions on macOS runners; they are not yet signed for the App Store.

## Architecture

```
Flutter (UI)  ──flutter_rust_bridge──  Rust core
                                        ├─ proto    frame / manifest
                                        ├─ net      discovery / TLS
                                        ├─ engine   chunk / resume / hash
                                        ├─ store    SQLite
                                        ├─ node     runtime + JSON API
                                        ├─ bridge   cdylib / staticlib for FFI
                                        └─ cli      nettest / harness
```

**Invariant:** Flutter never reads or writes file content. Only paths and file descriptors cross the FFI boundary.

Windows and macOS load `sparkdrop_bridge` as a dynamic library next to the
executable; Android loads it from the APK; iOS links the static library into the
Runner binary and resolves the symbols from the process.

## Repository layout

```
SparkDrop/
├─ app/                  Flutter (Windows, Android, macOS, iOS)
│  ├─ lib/core/          theme, tokens, layout, state, bridge, widgets
│  ├─ lib/features/      onboarding, home, send, transfers, history, devices, settings, watch
│  ├─ lib/l10n/          vi + en
│  ├─ android/           Kotlin shell + Gradle cargoNdk
│  ├─ ios/               Runner, Podfile, Rust static library build
│  ├─ macos/             Runner, Podfile, Rust dylib build
│  └─ assets/logo/       brand mark, platform icons, animation
├─ core/                 Cargo workspace
│  └─ crates/            proto · net · engine · store · node · bridge · api · cli
├─ docs/                 protocol · architecture · android · windows · apple · brand · benchmarks
├─ site/                 landing page (GitHub Pages)
├─ tools/                bench, fuzz
├─ scripts/              setup / check / run / package-windows
│  └─ windows/           launcher source for the single-file .exe
└─ .github/              CI, Apple builds, release workflow, issue forms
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
| Xcode | 16+ | iOS/macOS |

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
flutter run -d macos
flutter gen-l10n

# Android (Gradle invokes cargo ndk)
rustup target add armv7-linux-androideabi aarch64-linux-android x86_64-linux-android
flutter build apk --debug
flutter run -d <device-id>

# Apple (the Rust targets are built by the Xcode phase)
rustup target add aarch64-apple-darwin x86_64-apple-darwin \
  aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-ios
flutter build macos --release
flutter build ios --simulator --debug --no-codesign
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

- `send` accepts files and folders; folders keep their name under the destination. Multiple files and repeated sends run concurrently, each as its own transfer row.
- `SessionCommand::Cancel` is relayed to the peer on the control connection, including while a disconnected transfer is waiting to resume.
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
| [`docs/protocol.md`](docs/protocol.md) | Version 6 wire protocol |
| [`docs/architecture.md`](docs/architecture.md) | Layers, data flow, FFI, ADRs |
| [`docs/android.md`](docs/android.md) | Android build, foreground service, SAF, limits |
| [`docs/windows.md`](docs/windows.md) | Single-file packaging, first run, single instance |
| [`docs/apple.md`](docs/apple.md) | macOS/iOS build, Rust linking, Appetize preview, signing |
| [`docs/benchmarks.md`](docs/benchmarks.md) | Measured throughput and limits |

## Security

See [`SECURITY.md`](SECURITY.md). Report vulnerabilities through a private
channel; do not open a public issue. SparkDrop never sends file bytes to a
server, has no telemetry, and rejects a changed fingerprint before the PIN check.

## Community

- [`CONTRIBUTING.md`](CONTRIBUTING.md) — branches, checks and commit style.
- [`CODE_OF_CONDUCT.md`](CODE_OF_CONDUCT.md) — Contributor Covenant 2.1.
- [`SECURITY.md`](SECURITY.md) — private vulnerability reporting.
- [Issues](https://github.com/GnasValluk/SparkDrop/issues/new/choose) — bug
  reports and feature requests use forms that ask for the right diagnostics.
- [Discussions](https://github.com/GnasValluk/SparkDrop/discussions) — questions
  and design ideas.

## License

Apache License 2.0. See [`LICENSE`](LICENSE) and [`NOTICE`](NOTICE).
