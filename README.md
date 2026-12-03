<p align="center">
  <img src="app/assets/logo/logo_mark_256.png" width="96" alt="SparkDrop" />
</p>

<h1 align="center">SparkDrop</h1>

<p align="center"><strong>Nhanh · Riêng tư · Cục bộ</strong><br/>
Truyền file trực tiếp giữa các thiết bị trong cùng mạng nội bộ — không cloud, không tài khoản, không giới hạn dung lượng.</p>

---

## Tình trạng

**Giai đoạn:** M7 — Android.
Đã có mutual TLS 1.3, ghim fingerprint, N kết nối dữ liệu với `session_token`, ACK gộp, giới hạn in-flight, số luồng thích ứng, manifest theo trang, batch file nhỏ, xử lý trùng tên, journal resume, pause/resume/cancel, backoff kết nối lại, discovery qua mDNS + UDP multicast, ghép đôi PIN/QR với SAS, app desktop đầy đủ (kéo thả, tiến trình từng file, khay hệ thống, thông báo, chẩn đoán), và app Android chạy foreground service, multicast lock, chọn file qua SAF và lưu vào bộ nhớ riêng của ứng dụng.

| Hạng mục | Trạng thái |
|---|---|
| Cargo workspace + 8 crate | ✅ |
| Protocol frame + control message (postcard) | ✅ |
| TLS 1.3 mutual + fingerprint pinning | ✅ |
| `sparkdrop nettest` (TCP thô) | ✅ |
| CLI `send` / `receive` một file + BLAKE3 | ✅ |
| N kết nối dữ liệu + `session_token` + CHUNK_ACK | ✅ M2 |
| Engine: chunk layout, in-flight, luồng thích ứng, path policy | ✅ M2 |
| Manifest theo trang, batch, thư mục, mtime, chính sách trùng tên | ✅ M3 |
| Resume bền vững, pause/cancel, tự kết nối lại | ✅ M4 |
| Discovery mDNS/UDP, ghép đôi PIN/QR, trust store SQLite | ✅ M5 |
| Flutter shell + theme + logo động | ✅ |
| Cầu nối FFI Flutter + app desktop | ✅ M6 |
| Android: cargo-ndk, foreground service, multicast lock, SAF | ✅ M7 |
| iOS build | ⏸ Tạm hoãn (M8, chưa có Mac/iPhone) |
| macOS build | ⏸ Tạm hoãn (chưa có máy Mac) |

## Vì sao SparkDrop

- **Tốc độ LAN:** mục tiêu ≥ 90% băng thông TCP thô giữa hai máy desktop.
- **File khổng lồ:** 100 GB, hàng triệu file nhỏ, resume sau khi rớt mạng.
- **Riêng tư:** TLS 1.3 mutual, fingerprint pinning, không có server trung gian.
- **Bốn nền tảng:** Windows, macOS, Android, iOS — cùng một lõi Rust.

## Kiến trúc trong 30 giây

```
Flutter (UI)  ──flutter_rust_bridge──  Rust core
                                        ├─ proto    frame / manifest
                                        ├─ net      discovery / TLS
                                        ├─ engine   chunk / resume / hash
                                        ├─ store    SQLite
                                        ├─ node     runtime + JSON API
                                        ├─ bridge   cdylib cho FFI
                                        └─ cli      nettest / harness
```

Quy tắc bất biến: **Flutter không bao giờ đọc/ghi byte nội dung file.** Chỉ đường dẫn hoặc file descriptor đi qua FFI.

## Cấu trúc repo

```
SparkDrop/
├─ app/                  Flutter (Windows, macOS, Android, iOS)
│  ├─ lib/core/          theme, tokens, motion, widgets
│  ├─ lib/features/      home, send, transfers, history, devices, settings
│  ├─ lib/l10n/          vi + en
│  └─ assets/logo/       brand mark, platform icons, animation
├─ core/                 Cargo workspace
│  └─ crates/            proto · net · engine · store · node · bridge · api · cli
├─ docs/                 ui-ux-plan · brand · protocol · architecture
├─ tools/                bench, fuzz
├─ scripts/              setup / check / run
├─ .github/workflows/    CI
└─ plan.md               kế hoạch sản phẩm đầy đủ
```

## Bắt đầu

### Yêu cầu

| Công cụ | Phiên bản | Ghi chú |
|---|---|---|
| Flutter | ≥ 3.41 (Dart ≥ 3.11) | `flutter doctor` |
| Rust | stable ≥ 1.85 | `rustup` |
| Visual Studio Build Tools | 2022 + Desktop C++ | Windows desktop |
| Android SDK | API 36 + Build Tools 36 | Android |
| Android NDK | 28.2.13676358 | Android (do Flutter quy định) |
| `cargo-ndk` | 4.x | Android, cài bằng `cargo install cargo-ndk --locked` |
| Xcode | 16+ | iOS/macOS (chỉ trên macOS) |

### Cài đặt

```powershell
# Windows (PowerShell)
./scripts/setup.ps1      # kiểm tra toolchain, pub get, cargo fetch
./scripts/check.ps1      # fmt + clippy + test + flutter analyze + test
./scripts/run.ps1        # chạy app Windows
```

```bash
# macOS / Linux
make setup
make check
make run
```

### Lệnh thường dùng

```bash
# Rust
cd core
cargo test --workspace
cargo clippy --workspace --all-targets -- -D warnings
cargo fmt --all -- --check
cargo run -p sparkdrop-cli -- nettest --server

# Flutter
cd app
flutter analyze
flutter test
flutter run -d windows
flutter gen-l10n

# Android (Gradle tự gọi cargo ndk)
rustup target add aarch64-linux-android x86_64-linux-android
flutter build apk --debug
flutter run -d <device-id>
```

### Đo băng thông thô

Trên máy A:

```bash
cargo run -p sparkdrop-cli -- nettest --server
```

Trên máy B:

```bash
cargo run -p sparkdrop-cli -- nettest --client 192.168.1.20:47200 --seconds 10
```

Ghi kết quả vào [`docs/benchmarks.md`](docs/benchmarks.md). Mọi KPI phần trăm đều tính trên phép đo này.

### Truyền file hoặc thư mục (M3)

Máy nhận in ra fingerprint rồi chờ kết nối control và các kết nối dữ liệu:

```bash
cargo run -p sparkdrop-cli -- receive --out ./received --identity ./recv-id.bin
```

Máy gửi dùng đúng fingerprint đó để ghim chứng chỉ:

```bash
cargo run -p sparkdrop-cli -- send 192.168.1.20:47200 ./photos \
  --fingerprint <64-hex> --identity ./send-id.bin --streams 4
```

- `send` nhận cả file và thư mục; thư mục giữ nguyên tên gốc dưới thư mục nhận.
- File nhỏ hơn 256 KiB được gom vào batch 4 MiB; file lớn dùng chunk 4 MiB
  (desktop) / 2 MiB (mobile), tối đa 64 MiB mỗi frame.
- Trùng tên mặc định **đổi tên** (`name (1).ext`). Dùng `--overwrite` để ghi đè,
  `--skip` để giữ file cũ, `--skip-identical` để bỏ qua file giống hệt.
- Manifest theo trang tối đa 1.000 mục; phiên tối đa 5.000.000 mục và kiểm tra
  dung lượng trống trước khi nhận. `mtime` của file và thư mục được khôi phục.
- Mất mạng giữa chừng: bên gửi tự kết nối lại (1, 2, 4 … 30 s, tối đa 5 phút) và
  chỉ gửi các chunk còn thiếu. Tiến độ nằm trong
  `<thư-mục-nhận>/.sparkdrop-state/<session>.journal` nên resume được cả sau khi
  khởi động lại. Lệnh `send` in `session: <32-hex>`; lần sau thêm
  `--resume <32-hex>` để tiếp tục. Dừng/hủy bằng API `SessionCommand`
  (`Pause`/`Resume`/`Cancel`).
- Identity được lưu tại `%APPDATA%\SparkDrop\identity.bin` (Windows),
  `~/Library/Application Support/SparkDrop/identity.bin` (macOS) hoặc
  `~/.local/share/sparkdrop/identity.bin` (Linux). Kho tin cậy nằm cạnh identity
  (`sparkdrop.sqlite3`). Key store hệ điều hành sẽ vào ở M6.

### Khám phá và ghép đôi (M5)

Máy nhận hiển thị PIN 6 số và một link QR; máy gửi nhập PIN hoặc dán link QR.
Hai bên so một mã SAS 6 số rồi lưu fingerprint vào SQLite.

```bash
# Máy nhận: lắng nghe, in PIN + QR
cargo run -p sparkdrop-cli -- pair --listen --port 47200 --identity ./recv-id.bin

# Máy gửi: quét QR, hoặc nhập tay IP + PIN
cargo run -p sparkdrop-cli -- pair --qr 'sparkdrop://pair?host=...&port=...&fp=...&token=...'
cargo run -p sparkdrop-cli -- pair 192.168.1.20:47200 --pin 123456

# Cả hai bên thêm --yes để tự chấp nhận SAS trong phòng lab.
```

```bash
# Xem thiết bị trên LAN (mDNS + UDP multicast, hợp nhất theo device_id)
cargo run -p sparkdrop-cli -- discover --seconds 5

# Quản lý kho tin cậy
cargo run -p sparkdrop-cli -- trusted list
cargo run -p sparkdrop-cli -- trusted auto <device-id> on
cargo run -p sparkdrop-cli -- trusted remove <device-id>
```

- `pair --listen` cũng quảng bá thiết bị qua mDNS (`_sparkdrop._tcp.local.`) và UDP
  multicast `239.255.42.42:47201`; bản ghi hết hạn sau 90 s.
- QR chứa `host`, `port`, `fp` và `token` 32 byte dùng một lần. Nhập IP + PIN là
  đường dự phòng khi QR/mDNS/multicast bị chặn.
- Fingerprint đổi so với bản đã lưu bị chặn trước khi kiểm tra PIN; thiết bị lạ
  buộc so SAS. `auto_accept` chỉ có tác dụng với thiết bị đã tin cậy.

## Tài liệu

| Tài liệu | Nội dung |
|---|---|
| [`plan.md`](plan.md) | Kế hoạch sản phẩm, KPI, lộ trình M0–M10 |
| [`docs/ui-ux-plan.md`](docs/ui-ux-plan.md) | Design system, motion, màn hình, accessibility |
| [`docs/brand.md`](docs/brand.md) | Logo, màu, khoảng trống an toàn |
| [`docs/protocol.md`](docs/protocol.md) | Đặc tả giao thức v5 |
| [`docs/architecture.md`](docs/architecture.md) | Lớp, luồng dữ liệu, FFI, ADR |
| [`docs/android.md`](docs/android.md) | Build Android, foreground service, SAF, giới hạn M7 |
| [`docs/benchmarks.md`](docs/benchmarks.md) | Kết quả đo theo mốc |

## Bảo mật

Xem [`SECURITY.md`](SECURITY.md). Báo lỗi bảo mật qua kênh riêng, không mở issue công khai.

## Giấy phép

Repo riêng tư. Bản quyền © 2026. Mọi quyền được bảo lưu; chưa cấp giấy phép sử dụng/distribution.
