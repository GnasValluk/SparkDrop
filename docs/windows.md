# Windows: bản phát hành một tệp `.exe`

SparkDrop dùng Flutter cho giao diện và Rust cho lõi, nên bản build chuẩn của
Flutter là một thư mục (`sparkdrop.exe` + `data/` + DLL). Để người dùng chỉ cần
tải **một tệp**, repo có script đóng gói: nhúng toàn bộ bundle vào một launcher
nhỏ, launcher này giải nén ở lần chạy đầu rồi mở ứng dụng.

## Yêu cầu

| Công cụ | Ghi chú |
|---|---|
| Flutter ≥ 3.41 | `flutter build windows --release` |
| Rust stable | `cargo build -p sparkdrop-bridge --release` |
| Visual Studio Build Tools 2022 | Desktop C++ cho Flutter Windows |
| .NET Framework 4.x | `csc.exe` của Windows dùng để biên dịch launcher (có sẵn trên Windows 10/11) |

Không cần Inno Setup, NSIS hay 7-Zip.

## Chạy khi phát triển

CMake chỉ **chép** DLL cầu Rust vào bundle, không tự biên dịch nó. Trước lần
`flutter run`/`flutter build windows --debug` đầu tiên, hãy chạy:

```powershell
cd core
cargo build -p sparkdrop-bridge
```

Thiếu bước này, ứng dụng vẫn mở nhưng Trang chủ hiện banner đỏ *Rust bridge not
found* và node không khởi động. Bản debug tìm DLL theo thứ tự: cạnh
`sparkdrop.exe`, `build/windows/x64/runner/Debug/sparkdrop_bridge.dll`, rồi
`core/target/debug/sparkdrop_bridge.dll` (đường dẫn tương đối với thư mục làm
việc), cuối cùng là `core/target/release/sparkdrop_bridge.dll`.

## Đóng gói

```powershell
# Build release + tạo dist/SparkDrop-<version>.exe
./scripts/package-windows.ps1

# Dùng lại bundle release đã build
./scripts/package-windows.ps1 -SkipBuild

# Giữ thư mục staging và payload zip để kiểm tra
./scripts/package-windows.ps1 -KeepWork
```

Kết quả:

```
dist/SparkDrop-<version>.exe   # tệp duy nhất để phát hành
```

Script thực hiện:

1. `cargo build -p sparkdrop-bridge --release` (DLL Rust).
2. `flutter build windows --release` (bundle Flutter).
3. Sao bundle + `sparkdrop_bridge.dll` vào `dist/staging`, nén thành zip.
4. Biên dịch `scripts/windows/SparkDropBootstrap.cs` bằng `csc`, nhúng zip dưới
   dạng resource `SparkDrop.Payload`, xuất ra một `.exe` duy nhất.

## Launcher làm gì

- **Lần chạy đầu:** hiện splash nhỏ, giải nén payload vào
  `%LOCALAPPDATA%\SparkDrop\app`, rồi chạy `sparkdrop.exe`.
- **Các lần sau:** đọc `%APPDATA%\SparkDrop\install.txt` (do màn hình chào mừng
  ghi lại) và mở bản cài ở thư mục người dùng đã chọn. Nếu thư mục đó không còn,
  launcher quay về `%LOCALAPPDATA%\SparkDrop\app`.
- **Nâng cấp:** launcher so `version.txt` trong thư mục cài với phiên bản nhúng
  trong `.exe`. Nếu khác, launcher ghi đè bundle tại chỗ rồi mới mở, nên chạy
  `.exe` mới cập nhật đúng bản cài cũ. Đóng SparkDrop trước khi nâng cấp.
- Launcher không giữ tiến trình: sau khi `Process.Start`, nó thoát ngay, nên
  không có cửa sổ phụ trong Task Manager.

## Màn hình chào mừng lần đầu

Lần chạy đầu tiên trên máy chưa có `identity.bin` sẽ mở `/welcome`:

- logo động, ngôn ngữ đang chọn;
- chọn **ngôn ngữ** (vi/en) và **chủ đề** (system/light/dark);
- chọn **thư mục cài đặt** — ứng dụng đang chạy sẽ sao chép bundle sang đó;
- bật/tắt **lối tắt Desktop** (dùng `IShellLink` trong Windows runner, không cần
  plugin Flutter hay PowerShell);
- nút **Để sau** chỉ lưu lựa chọn, không sao chép.

Thiết lập được lưu ở:

| Tệp | Nội dung |
|---|---|
| `%APPDATA%\SparkDrop\preferences.json` | ngôn ngữ, chủ đề, đã hoàn tất onboarding, thư mục cài, lựa chọn shortcut |
| `%APPDATA%\SparkDrop\install.txt` | đường dẫn bản cài để launcher mở trực tiếp |

Máy đã có `identity.bin` hoặc `sparkdrop.sqlite3` (bản beta trước đây) sẽ bỏ qua
màn hình chào mừng để không làm gián đoạn người dùng cũ.

## Đặt lại và gỡ cài đặt

Cài đặt → **Bảo trì** có hai thao tác phá huỷ, đều hỏi xác nhận:

- **Đặt lại ứng dụng:** dừng node, xoá `%APPDATA%\SparkDrop` (identity, SQLite,
  `preferences.json`, `install.txt`) rồi mở lại ứng dụng ở `/welcome`. Bản cài và
  tệp đã nhận không bị xoá.
- **Gỡ cài đặt ứng dụng:** dừng node, xoá dữ liệu ứng dụng, lối tắt Desktop và
  bản cài (`%LOCALAPPDATA%\SparkDrop` hoặc thư mục người dùng đã chọn nếu đó là
  thư mục SparkDrop riêng). Tệp đã nhận không bị xoá.

Windows không cho xoá tệp đang chạy, nên SparkDrop giao việc cho một script
PowerShell chạy nền: script chờ tiến trình hiện tại thoát rồi mới xoá, và thử
lại vài lần nếu tệp còn bị khoá. Thư mục dùng chung (Desktop, Documents, ổ đĩa)
không bị xoá toàn bộ; chỉ thư mục cài riêng chứa đúng bộ tệp SparkDrop mới được
xoá.

## Nhật ký chẩn đoán

Node ghi một dòng cho mỗi mốc của tầng phiên (chấp nhận, resume, mất kết nối,
bỏ cuộc, lỗi phía nhận) vào `%APPDATA%\SparkDrop\logs\sparkdrop.log`. Tệp xoay
vòng khi vượt 4 MiB và giữ một bản `sparkdrop.log.1`, không chứa nội dung file.
Cài đặt → **Xuất log** ghi thêm snapshot JSON (trạng thái, peer, transfer, cảnh
báo, 2.000 dòng log gần nhất) vào cùng thư mục để gửi kèm báo lỗi.

## Một tiến trình duy nhất

`app/windows/runner/main.cpp` tạo named mutex
`Local\SparkDrop.SingleInstance`. Nếu đã có instance:

1. tìm cửa sổ `SparkDrop`, khôi phục nếu đang thu nhỏ, đưa lên trước;
2. instance mới thoát ngay, không khởi động node thứ hai.

Nhờ vậy cổng TCP 47200, identity, tray icon và SQLite không bị tranh chấp khi
người dùng bấm biểu tượng lần nữa.

## Thông báo

- Runner đặt `SetCurrentProcessExplicitAppUserModelID(L"app.sparkdrop.sparkdrop")`
  để Windows nhóm cửa sổ, tray và thông báo dưới đúng danh tính SparkDrop.
- Kênh `sparkdrop/desktop.notify` nhận `title`, `body`, `type`, `route` và `id`;
  runner hiển thị balloon qua tray icon vì ứng dụng chưa có shortcut Start Menu
  đã đăng ký toast.
- `type` chọn icon/âm thanh: `offer`/`started`/`completed`/`paired`/`pairing`
  dùng `NIIF_USER`, `failed` dùng `NIIF_WARNING`, còn lại `NIIF_INFO`; mọi
  balloon đặt `NIIF_RESPECT_QUIET_TIME` để tôn trọng giờ yên tĩnh của Windows.
- Bấm balloon sẽ mở cửa sổ và gửi `route` ngược lại Dart qua kênh
  `sparkdrop/desktop`, nên thông báo lời mời mở đúng màn hình Truyền và thông báo
  ghép đôi mở đúng màn hình Thiết bị.
- Nếu tray chưa tạo được, thông báo bị bỏ qua im lặng; luồng truyền không bị ảnh
  hưởng.
- Dart quyết định có gửi hay không qua `NotificationService` (bật tổng, lời mời,
  bắt đầu truyền, kết quả, yêu cầu ghép đôi, chỉ khi chạy nền, chống trùng theo
  phiên).

## Thông tin link và cài đặt mạng

- Runner trả lời `sparkdrop/desktop.networkLinks` bằng `GetAdaptersAddresses`
  (không parse `netsh`): loại link, tên adapter, IPv4/IPv6, prefix, tốc độ liên
  kết. APIPA `169.254/16` vẫn hiện để Ethernet cáp trực tiếp dùng được.
- `openNetworkSettings` mở `ms-settings:network-mobilehotspot`,
  `ms-settings:network-wifi` hoặc `ms-settings:network-status`. SparkDrop không
  tự bật hotspot; người dùng bật trong Windows Settings rồi làm mới.
- Wi-Fi Direct không được hỗ trợ trên Windows; chỉ Android ↔ Android.

## Giới hạn đã biết

- Chưa ký số: Windows SmartScreen có thể cảnh báo ở lần chạy đầu.
- Windows ARM64: bản phát hành là x64 và chạy qua chế độ tương thích của
  Windows 11 ARM64. Flutter 3.41 stable không phát hành engine `windows-arm64`
  nên chưa thể tạo bản native trên máy build hiện tại.
- `.exe` chỉ chứa kiến trúc đã build (mặc định x64) và lớn hơn bản zip bundle vì
  phải mang theo payload.
- Chưa có tự động cập nhật: phát hành bản mới bằng cách chạy lại script và thay
  tệp; người dùng chạy `.exe` mới sẽ ghi đè bản cài cũ.
- Gỡ cài đặt thủ công nếu cần: dùng **Cài đặt → Gỡ cài đặt ứng dụng**, hoặc xoá
  lối tắt Desktop, thư mục cài đặt đã chọn và `%LOCALAPPDATA%\SparkDrop`. Dữ liệu
  nhận/lịch sử nằm ở thư mục người dùng chọn trong ứng dụng, không bị xoá theo.
- macOS/iOS vẫn tạm hoãn; tài liệu này chỉ áp dụng cho Windows.
