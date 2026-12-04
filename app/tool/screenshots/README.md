# Screenshot and logo tools

These are explicit tools, not part of the normal test suite, because their
output depends on the host font renderer.

## Screens

```powershell
cd app
flutter test tool/screenshots/capture_screenshots_test.dart
```

The harness renders 1280×800 desktop and 390×844 mobile at 2× with a fake
node: online/offline devices, a running transfer, history, diagnostics, the
peer probe sheet, notices, pair/offer dialogs and the three logo phases. It
writes PNG files to `docs/screenshots/`.

## Logo animation

```powershell
cd app
flutter test tool/logo/export_logo_test.dart
```

Frames land in `build/logo-frames/{start,loop,end}/`. To compose the WebP files
used by README and `docs/brand.md`, run from the repository root:

```powershell
powershell -ExecutionPolicy Bypass -File scripts/render-logo.ps1
```

The script requires ImageMagick 7 (`magick`) or `ffmpeg` with libwebp.
