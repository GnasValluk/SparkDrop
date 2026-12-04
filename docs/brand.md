# SparkDrop — Brand & Logo

## 1. Ý tưởng

Logo là một **quả cầu cam** bị cắt bởi ba dải cong đồng tâm, tạo cảm giác các lớp
dữ liệu đang lan ra từ lõi. Ở giữa là **ngôi sao bốn cánh đục rỗng** — khoảnh
khắc một tia lửa bật ra khi file được thả vào thiết bị nhận.

- Quả cầu: một điểm phát duy nhất trong mạng nội bộ.
- Ba dải cong: các luồng dữ liệu song song, cùng bắt đầu từ một tâm.
- Sao bốn cánh: "spark" — tốc độ, sự tức thời; phần đục rỗng giúp mark đọc được
  trên cả nền sáng và tối.
- Màu cam `#FF6A1A`: năng lượng, tốc độ, khác biệt với gam xanh/tím phổ biến của
  các app truyền file.

Không có chữ trong mark. Mark phải đọc được ở 16 px (favicon/tray) và 1024 px
(store icon).

## 2. Tài sản

| Tệp | Mục đích |
|---|---|
| `app/assets/logo/logo_mark.svg` | **Nguồn hình học chính** cho UI |
| `app/assets/logo/logo_mark_256.png` | Mark cho README và tài liệu |
| `app/assets/logo/logo_mark_512.png` / `_1024.png` | Mark cho tài liệu, splash |
| `app/assets/logo/logo_mark_black_512.png` / `_white_512.png` | Bản một màu |
| `docs/screenshots/logo-start.webp` / `_loop.webp` / `_end.webp` | Ảnh động 3 pha cho README/tài liệu |
| `app/tool/logo/export_logo_test.dart` + `scripts/render-logo.ps1` | Render lại ảnh động từ widget thật |
| `docs/promo/` + `scripts/render-promo.ps1` | Gói material video: promo quảng cáo 6 cảnh và demo sử dụng 12 bước (frame 16:9, cutout, thumbnail, MP4) |
| `app/assets/logo/app_icon.png` | App icon nền cam, bo góc |
| `app/assets/logo/app_icon_foreground.png` / `_monochrome.png` | Adaptive icon Android 13 |
| `app/windows/runner/resources/app_icon.ico` | Icon Windows + tray |
| `app/macos/Runner/Assets.xcassets/AppIcon.appiconset/` | Icon macOS |
| `app/ios/Runner/Assets.xcassets/AppIcon.appiconset/` | Icon iOS |
| `app/android/app/src/main/res/mipmap-*/` | Icon Android (kèm adaptive) |

UI **không** scale PNG/GIF. `core/widgets/spark_logo.dart` vẽ lại hình học SVG
bằng `CustomPainter`, nên mark sắc nét ở mọi kích thước và có thể animate mà
không bị răng cưa. `logo_mark_loop.gif` chỉ còn là tư liệu lịch sử, không được
bundle vào app.

Bộ asset gốc (mọi kích thước, animation APNG/WebP/MP4, spritesheet) được lưu
ngoài repo; khi cần cập nhật, thay trực tiếp các tệp trên và chạy lại
`flutter build`.

## 3. Màu

| Vai trò | Hex | Ghi chú |
|---|---|---|
| Cam chính | `#FF6A1A` | Màu mark và nền nút hành động chính ở theme sáng |
| Cam đậm | `#D64000` | Chữ, icon và link trên nền sáng (WCAG AA) |
| Cam nhạt | `#FFF4EE` | Nền nhấn rất nhẹ ở theme sáng |
| Trắng | `#F4F4F1` | Mark và hành động chính ở theme tối |
| Đen | `#1A1A19` | Chữ ở theme sáng |
| Nền tối | `#0B0B0C` | App dark |
| Nền sáng | `#FCFBFA` | App light (gần trắng, ấm rất nhẹ) |

Không dùng gradient trong UI. Trên nền ảnh phức tạp, đặt mark trong khối nền
trắng hoặc `#0B0B0C` bo góc.

## 4. Khoảng trống an toàn

Đơn vị `x` = đường kính quả cầu / 10.

- Khoảng trống tối thiểu quanh mark: `1x` mỗi phía.
- Lockup ngang: khoảng cách giữa mark và chữ = `1.5x`.
- Kích thước tối thiểu: mark 16 px (số), 24 px (màn hình); wordmark rộng 120 px.
- App icon: mark chiếm ~60% diện tích, không thêm chữ.

## 5. Nên / Không nên

| Nên | Không nên |
|---|---|
| Dùng hình học SVG làm nguồn, vẽ vector trong UI | Scale PNG/GIF nhỏ làm mark mờ/răng cưa |
| Dùng bản trắng ở theme tối, cam ở theme sáng | Đặt cam `#FF6A1A` làm nút chính trên nền tối |
| Giữ nguyên hình học quả cầu và sao | Xoay, nghiêng, lật mark |
| Dùng mark một mình khi đã nhận diện | Thêm chữ vào trong mark |
| Wordmark chữ "SparkDrop" liền | Viết "Spark Drop" trong lockup chính |

## 6. Ứng dụng

- **Windows:** `app_icon.ico` (16→256) cho cửa sổ, taskbar và tray.
- **macOS:** `AppIcon.appiconset` có padding + bóng chuẩn macOS; menu bar dùng
  bản template một màu.
- **Android:** adaptive icon (foreground/background/monochrome) trong
  `mipmap-anydpi-v26`; mark nằm trong safe zone 66/108 dp.
- **iOS:** asset 1024 không alpha; iOS tự bo góc.
- **Splash:** nền `#0B0B0C`, mark 128 px, fade + scale 0.96→1 trong 560 ms.
- **Tài liệu:** mark trên nền trắng; dark mode dùng bản trắng.
- **Favicon/web:** mark 32/16 px, bỏ chi tiết nhỏ nếu < 24 px.
- **UI:** `SparkLogo` vẽ vector, màu lấy từ `SparkPalette.brand`; animation loop
  2,6 s (pulse + ring) và tắt khi giảm chuyển động.

### 6.1. Ba pha animation

<p align="center">
  <img src="screenshots/logo-start.webp" width="150" alt="Pha start" />
  <img src="screenshots/logo-loop.webp" width="150" alt="Pha loop" />
  <img src="screenshots/logo-end.webp" width="150" alt="Pha end" />
</p>

| Pha | Thời lượng | Nội dung | Dùng ở |
|---|---|---|---|
| `start` | 1100 ms | Quả cầu, ba dải và sao lắp vào; dải sáng chạy một lượt | Welcome, splash, lần đầu mở |
| `loop` | 2400 ms | Sao pulse nhẹ, highlight chạy trong dải, một vòng ring lan ra | About, drop zone hover |
| `end` | 800 ms | Sao co về tâm, mark thu nhỏ và mờ dần | Kết thúc truyền, rời welcome |

- `start` kết thúc đúng ở trạng thái `loop` tại `t = 0`, không nhảy hình.
- Ở chế độ **Nhẹ** `start`/`end` rút còn 140 ms và loop dừng ở mark tĩnh;
  **Tắt** (hoặc cờ giảm chuyển động của hệ thống) chỉ vẽ mark tĩnh, không tạo
  ticker.
- Không xoay, lật hay méo hình học mark trong bất kỳ pha nào.
- Tia sáng chỉ chạy trong hình tròn của mark và luôn đi **phía sau** ngôi sao:
  ngôi sao che tia, không để tia phủ lên mặt sao.
- Ảnh WebP ở trên được render trực tiếp từ `SparkLogo` bằng
  `app/tool/logo/export_logo_test.dart`, sau đó ghép khung hình bằng
  `scripts/render-logo.ps1` (cần ImageMagick 7 hoặc ffmpeg).

## 7. Giọng điệu

- Tên thương hiệu luôn viết **SparkDrop** (một từ, D hoa).
- Tagline: **Fast · Private · Local** (EN), **Nhanh · Riêng tư · Cục bộ** (VI).
- Không dùng "Spark Drop", "SPARKDROP" trong nội dung người dùng; mã nguồn dùng
  `sparkdrop`.
