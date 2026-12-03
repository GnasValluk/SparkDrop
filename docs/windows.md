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

- logo động, lời chào theo giờ và ngôn ngữ đang chọn;
- chọn **ngôn ngữ** (vi/en) và **chủ đề** (system/light/dark);
- chọn **thư mục cài đặt** — ứng dụng đang chạy sẽ sao chép bundle sang đó;
- bật/tắt **lối tắt Desktop** (dùng `IShellLink` trong Windows runner, không cần
  plugin Flutter hay PowerShell);
- nút **Bỏ qua** chỉ lưu lựa chọn, không sao chép.

Thiết lập được lưu ở:

| Tệp | Nội dung |
|---|---|
| `%APPDATA%\SparkDrop\preferences.json` | ngôn ngữ, chủ đề, đã hoàn tất onboarding, thư mục cài, lựa chọn shortcut |
| `%APPDATA%\SparkDrop\install.txt` | đường dẫn bản cài để launcher mở trực tiếp |

Máy đã có `identity.bin` hoặc `sparkdrop.sqlite3` (bản beta trước đây) sẽ bỏ qua
màn hình chào mừng để không làm gián đoạn người dùng cũ.

## Một tiến trình duy nhất

`app/windows/runner/main.cpp` tạo named mutex
`Local\SparkDrop.SingleInstance`. Nếu đã có instance:

1. tìm cửa sổ `SparkDrop`, khôi phục nếu đang thu nhỏ, đưa lên trước;
2. instance mới thoát ngay, không khởi động node thứ hai.

Nhờ vậy cổng TCP 47200, identity, tray icon và SQLite không bị tranh chấp khi
người dùng bấm biểu tượng lần nữa.

## Giới hạn đã biết

- Chưa ký số: Windows SmartScreen có thể cảnh báo ở lần chạy đầu.
- `.exe` chỉ chứa kiến trúc đã build (mặc định x64) và lớn hơn bản zip bundle vì
  phải mang theo payload.
- Chưa có tự động cập nhật: phát hành bản mới bằng cách chạy lại script và thay
  tệp; người dùng chạy `.exe` mới sẽ ghi đè bản cài cũ.
- Gỡ cài đặt thủ công: xoá lối tắt Desktop, thư mục cài đặt đã chọn và
  `%LOCALAPPDATA%\SparkDrop`. Dữ liệu nhận/lịch sử nằm ở thư mục người dùng chọn
  trong ứng dụng, không bị xoá theo.
- macOS/iOS vẫn tạm hoãn; tài liệu này chỉ áp dụng cho Windows.
