# SparkDrop app

Flutter front end for SparkDrop (Windows, macOS, Android, iOS).

```bash
flutter pub get
flutter gen-l10n        # after editing lib/l10n/*.arb
flutter run -d windows
flutter analyze
flutter test

# Android: Gradle builds the Rust bridge with cargo ndk first
rustup target add aarch64-linux-android x86_64-linux-android
cargo install cargo-ndk --locked   # once
flutter build apk --debug
```

See [`../docs/android.md`](../docs/android.md) for the Android shell, SAF picker
and foreground service.

## Layout

```
lib/
├─ app.dart                 MaterialApp.router, theme + locale wiring
├─ main.dart                ProviderScope entry point
├─ core/
│  ├─ bridge/               JSON command client + models for the Rust node
│  ├─ desktop/              native tray, notifications, drag-and-drop
│  ├─ platform/             Android shell channel (paths, SAF, foreground service)
│  ├─ routing/              go_router: 5-tab shell + send/diagnostics
│  ├─ state/                Riverpod theme, locale and node state
│  ├─ theme/                tokens, palette extension, light/dark ThemeData
│  ├─ utils/                byte/speed/ETA formatting
│  └─ widgets/              logo, radar, cards, progress ring, drop zone…
├─ features/                home, send, transfers, history, devices,
│                           settings, diagnostics, shell
├─ src/rust/                flutter_rust_bridge generated bindings
└─ l10n/                    Vietnamese (default) + English ARB files
```

The app talks to `sparkdrop-node` through a single JSON command API exposed by
`sparkdrop-bridge`. Build the bridge first:

```bash
cd ../core
cargo build -p sparkdrop-bridge
cd ../app
flutter run -d windows
```

Design rules, tokens and motion specs live in
[`../docs/ui-ux-plan.md`](../docs/ui-ux-plan.md). Brand assets live in
`assets/logo/` and are documented in [`../docs/brand.md`](../docs/brand.md).
