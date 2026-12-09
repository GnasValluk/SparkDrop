# Apple platforms (macOS and iOS)

SparkDrop reuses the same Flutter UI and Rust core on Apple platforms. The
build glue lives in `app/macos/` and `app/ios/`, and CI produces the downloadable
artifacts without a Mac in the loop.

| Target | Artifact | Status |
|---|---|---|
| macOS 11+ (arm64 + x86_64) | `SparkDrop-<version>-macos.zip` | Built on every release; not yet run on physical test hardware |
| iOS 13+ Simulator | `SparkDrop-<version>-ios-simulator.zip` | Built on every release; for Appetize.io previews and Xcode Simulator |
| iOS device / App Store | — | Blocked on an Apple Developer account, signing certificate and provisioning profile |

Nothing in this document claims the Apple builds were validated on real Apple
hardware. They compile in CI; manual testing is tracked in the issue tracker.

## How the Rust bridge is linked

`sparkdrop-bridge` already builds both `cdylib` and `staticlib`.

- **macOS** — `app/macos/build_rust.sh` builds `libsparkdrop_bridge.dylib` for
  every architecture in `$ARCHS`, lipos them, copies the result to
  `SparkDrop.app/Contents/MacOS/` and ad-hoc signs it. `NodeService` loads it
  with `ExternalLibrary.open()`.
- **iOS** — Apple does not allow loading an unsigned dylib, so the static
  library is linked into the Runner binary. `app/ios/build_rust.sh` builds
  `aarch64-apple-ios-sim` and `x86_64-apple-ios` for the simulator (or
  `aarch64-apple-ios` for a device) and writes a universal
  `app/ios/Rust/libsparkdrop_bridge.a`. The Xcode target links it with
  `-force_load` (see `app/ios/Flutter/*.xcconfig`) and the Dart side calls
  `ExternalLibrary.process()`.

Both scripts run as Xcode build phases named **Build Rust Bridge**, so
`flutter run -d macos` and Xcode builds work without a manual cargo step. Set
`SPARKDROP_SKIP_RUST=1` to reuse an existing library.

## Local build

```bash
# One-time targets
rustup target add aarch64-apple-darwin x86_64-apple-darwin \
  aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-ios

cd app
flutter pub get
flutter gen-l10n

# macOS
flutter build macos --release
open build/macos/Build/Products/Release/SparkDrop.app

# iOS Simulator
flutter build ios --simulator --debug --no-codesign
xcrun simctl boot "iPhone 15"
xcrun simctl install booted build/ios/iphonesimulator/Runner.app
xcrun simctl launch booted app.sparkdrop.sparkdrop
```

The release build is universal: Flutter builds a generic macOS destination and
the Rust script produces a matching fat dylib.

## Security and sandbox notes

- The macOS app is distributed outside the App Store without a provisioning
  profile. The App Sandbox is disabled in `Runner/Release.entitlements` because
  sandboxed multicast discovery needs Apple's multicast entitlement, which is
  only granted through a signed developer account. `com.apple.security.cs.disable-library-validation`
  lets the ad-hoc signed dylib load.
- The app is **not notarised**. Gatekeeper will warn on first launch: right
  click → **Open**, or `xattr -dr com.apple.quarantine SparkDrop.app`.
- iOS 14+ restricts multicast and broadcast for apps without
  `com.apple.developer.networking.multicast`, so automatic discovery in the
  Simulator is best-effort. Manual IP pairing paths remain the reliable option.
- The iOS build has no document picker bridge yet: receiving works into
  `Documents/SparkDrop` (visible in the Files app through `UIFileSharingEnabled`),
  while sending requires a picker integration that will land with the device
  build.

## CI

`.github/workflows/apple.yml` runs on `macos-14` for pushes to `main`, pull
requests that touch Apple code, and manual dispatches. It uploads two artifacts:

- `ios-simulator-app` — a zip that contains `Runner.app`.
- `macos-app` — a zip that contains `SparkDrop.app`.

### Try the iOS build in a browser

1. Open the latest **Apple builds** run in the Actions tab.
2. Download the `ios-simulator-app` artifact and unzip it locally (the artifact
   is already a zip of `Runner.app`, so upload it as-is).
3. Go to <https://appetize.io/upload>, sign in, and upload the zip.
4. Pick an iPhone profile and press **Play**. The app boots in the browser;
   discovery needs a network the emulator can reach, so the UI and onboarding
   are the parts worth previewing.

The same zip can be dropped on the Xcode Simulator after unzipping.
