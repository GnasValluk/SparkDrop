# AGENTS.md

Hướng dẫn cho AI agent và người đóng góp làm việc trong repo này. Đọc file này
trước khi sửa mã; các quy ước chi tiết nằm trong `docs/` và `CONTRIBUTING.md`.

## Dự án

SparkDrop là không gian chia sẻ riêng ngang hàng trong LAN (truyền file, trò
chuyện cục bộ, kiểm chứng media), lõi Rust + giao diện Flutter. Không có server
trung gian; mọi kết nối dùng TLS 1.3 mutual với fingerprint pinning. Tên cũ
`Meshgate` chỉ còn trong đường dẫn thư mục local
(`D:\codespace\Meshgate`) — không dùng lại tên này trong mã, tài liệu, UI hay
gói phát hành.

- Repo: `GnasValluk/SparkDrop`
- Bundle/app id: `app.sparkdrop.sparkdrop`
- CLI và binary: `sparkdrop`
- QR: `sparkdrop://`; mDNS: `_sparkdrop._tcp.local.`
- Protocol hiện tại: **v6**; TCP `47200`, UDP discovery `47201`, multicast
  `239.255.42.42`
- Màu thương hiệu: cam `#FF6A1A`, gradient `#FF8B3E` → `#E9500A`

## Trạng thái nền tảng

| Nền tảng | Trạng thái | Ghi chú |
|---|---|---|
| Windows | ✅ build và kiểm thử | Nền tảng desktop chính |
| Android | ✅ M7, đã chạy trên emulator | Cần kiểm thử thêm trên máy thật |
| macOS | 🟡 build trên CI | `SparkDrop.app` universal (arm64 + x86_64); chưa chạy trên máy Mac thật |
| iOS | 🟡 build trên CI | `Runner.app` cho Simulator + Appetize.io; chưa ký cho thiết bị (M8) |
| Linux | ⚠️ chưa kiểm thử | Có đường code, không nằm trong phạm vi hiện tại |

**Không** tuyên bố đã kiểm thử macOS/iOS trên phần cứng thật khi chưa có.
Apple build do CI tạo (`.github/workflows/apple.yml`); khi có Mac/iPhone, chạy
lại trên máy thật rồi mới đổi trạng thái thành ✅. Giữ nguyên nhánh mã
desktop/iOS hiện có để không phải viết lại.

## Cấu trúc

```
core/                     Cargo workspace
  crates/sparkdrop-proto    frame, manifest, control message
  crates/sparkdrop-net      TLS, discovery, pairing
  crates/sparkdrop-engine   chunk, hash, resume, path policy
  crates/sparkdrop-store    SQLite trust/history
  crates/sparkdrop-node     runtime + JSON command API
  crates/sparkdrop-bridge   cdylib/staticlib cho Flutter (FRB)
  crates/sparkdrop-cli      CLI, nettest, harness
app/                      Flutter (Windows, Android; macOS/iOS tạm hoãn)
  lib/core/               bridge, platform, state, theme, routing
  lib/features/           home, send, transfers, history, devices, settings
  android/                Kotlin shell + Gradle cargoNdk
docs/                     protocol, architecture, android, brand, benchmark
```

Ranh giới bất biến: **Flutter không đọc/ghi byte nội dung file.** Chỉ đường dẫn
hoặc file descriptor đi qua FFI. Mọi thao tác mạng, hash, ghi file nằm trong
Rust.

## Lệnh thường dùng

```bash
# Rust (chạy trong core/)
cargo fmt --all -- --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace -- --test-threads=1
cargo build -p sparkdrop-bridge

# Soak/công suất (release, loopback)
$env:SPARKDROP_SOAK_SECONDS='60'; $env:SPARKDROP_SOAK_FILE_MIB='16'
cargo test -p sparkdrop-net --release --test soak -- --ignored --nocapture

# Fuzz parser (Linux/WSL; không chạy trên Windows)
cargo +nightly fuzz run frame -- -max_total_time=60

# Flutter (chạy trong app/)
dart format lib test
flutter analyze
flutter test
flutter build windows --debug

# Android
rustup target add armv7-linux-androideabi aarch64-linux-android x86_64-linux-android
cargo install cargo-ndk --locked
flutter build apk --debug
adb install -r build/app/outputs/flutter-apk/app-debug.apk
adb shell am start -n app.sparkdrop.sparkdrop/.MainActivity

# Apple (Xcode phase tự build Rust; cần target tương ứng)
rustup target add aarch64-apple-darwin x86_64-apple-darwin \
  aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-ios
flutter build macos --release
flutter build ios --simulator --debug --no-codesign
```

`cargo test` phải chạy `--test-threads=1`: test hủy phiên nhạy thời gian sẽ
flaky khi chạy song song. Trên Windows, nếu CMake báo `No target "meshgate"`,
xóa `app/build/windows` rồi build lại.

## Quy ước mã

- Rust: `unsafe_code = "deny"` toàn workspace; `sparkdrop-net` deny thêm
  `dbg_macro`. Không `unwrap()` trên đường chạy thật; lỗi phải có ngữ cảnh.
- Flutter: không hard-code màu/kích thước trong `features/`; dùng token ở
  `lib/core/theme/`. Chuỗi người dùng nằm trong `lib/l10n/*.arb` (vi mặc định,
  en), không nối chuỗi trong code.
- Thay đổi giao thức phải cập nhật `docs/protocol.md` và version/capability.
- Thay đổi hiệu năng phải kèm số đo trong `docs/benchmarks.md`.
- Commit theo Conventional Commits: `feat(scope): ...`, `fix(scope): ...`.
  Cập nhật `CHANGELOG.md` cho thay đổi người dùng thấy được.

## Android

- Gradle task `cargoNdk` build `sparkdrop-bridge` cho `arm64-v8a` và `x86_64`,
  chạy trước `merge*JniLibFolders`. Không commit
  `app/android/app/src/main/jniLibs/` — đó là đầu ra build.
- `MainActivity` sở hữu kênh `sparkdrop/platform`: đường dẫn app, SAF picker,
  mở file qua FileProvider, multicast lock, foreground service.
- SAF không trả đường dẫn filesystem: file được sao vào `cacheDir/picked/` rồi
  mới gửi. Bản ghi nhận nằm trong vùng đệm riêng của ứng dụng; khi phiên xong,
  `MainActivity` tự sao sang thư mục SAF người dùng chọn hoặc
  `Download/SparkDrop` công khai.
- `TransferService` là foreground service `dataSync`, giữ `PARTIAL_WAKE_LOCK`
  và multicast lock; notification cập nhật tối đa 2 giây/lần.
- Rust không đọc biến môi trường desktop trên Android; Dart truyền `identity`,
  `store`, `receive_dir`, `name` trong lệnh `start`.
- `rfd` và picker desktop chỉ là dependency desktop; bản mobile trả rỗng và
  dùng picker native.
- Chi tiết build/kiểm thử: `docs/android.md`.

## Trước khi kết thúc một thay đổi

1. Chạy fmt/clippy/test Rust và dart format/analyze/test Flutter.
2. Build nền tảng bị ảnh hưởng (Windows và/hoặc APK Android).
3. Cập nhật `CHANGELOG.md`, README/docs liên quan nếu hành vi thay đổi.
4. Không commit file build, `jniLibs`, `app/build/`, `core/target/`.
5. Báo rõ phần nào đã kiểm chứng và phần nào còn là giả định.
