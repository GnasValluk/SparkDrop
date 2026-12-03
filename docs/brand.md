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
| `app/assets/logo/logo_mark.svg` | Vector gốc của mark |
| `app/assets/logo/logo_mark_256.png` | Mark RGBA cho UI (logo trong app) |
| `app/assets/logo/logo_mark_512.png` / `_1024.png` | Mark cho tài liệu, splash |
| `app/assets/logo/logo_mark_black_512.png` / `_white_512.png` | Bản một màu |
| `app/assets/logo/app_icon.png` | App icon nền cam, bo góc |
| `app/assets/logo/app_icon_foreground.png` / `_monochrome.png` | Adaptive icon Android 13 |
| `app/assets/logo/animation/logo_mark_loop.gif` | Animation loop cho UI |
| `app/windows/runner/resources/app_icon.ico` | Icon Windows + tray |
| `app/macos/Runner/Assets.xcassets/AppIcon.appiconset/` | Icon macOS |
| `app/ios/Runner/Assets.xcassets/AppIcon.appiconset/` | Icon iOS |
| `app/android/app/src/main/res/mipmap-*/` | Icon Android (kèm adaptive) |

Bộ asset gốc (mọi kích thước, animation APNG/WebP/MP4, spritesheet) được lưu
ngoài repo; khi cần cập nhật, thay trực tiếp các tệp trên và chạy lại
`flutter build`.

## 3. Màu

| Vai trò | Hex | Ghi chú |
|---|---|---|
| Cam chính | `#FF6A1A` | Màu mark, CTA, trạng thái hoạt động |
| Gradient sáng | `#FF8B3E` | Đầu gradient của icon |
| Gradient tối | `#E9500A` | Cuối gradient của icon |
| Cam đậm | `#C24707` | Chữ/nút trên nền sáng (WCAG AA) |
| Cam nhạt | `#FFF3EB` | Nền nhấn, chip, hover |
| Trắng | `#FFFFFF` | Mark trên nền cam |
| Đen | `#111111` | Mark một màu trên nền sáng |
| Nền tối | `#0B0C1C` | App dark |

Không đổi thứ tự gradient, không thêm màu lạnh vào mark. Trên nền ảnh phức tạp,
đặt mark trong khối nền trắng hoặc `#0B0C1C` bo góc.

## 4. Khoảng trống an toàn

Đơn vị `x` = đường kính quả cầu / 10.

- Khoảng trống tối thiểu quanh mark: `1x` mỗi phía.
- Lockup ngang: khoảng cách giữa mark và chữ = `1.5x`.
- Kích thước tối thiểu: mark 16 px (số), 24 px (màn hình); wordmark rộng 120 px.
- App icon: mark chiếm ~60% diện tích, không thêm chữ.

## 5. Nên / Không nên

| Nên | Không nên |
|---|---|
| Dùng SVG/PNG gốc, scale theo tỉ lệ | Kéo giãn, bóp méo |
| Đặt trên nền tương phản cao | Đặt trên ảnh không có lớp phủ |
| Dùng bản trắng/đen khi cần một màu | Đổi màu mark sang xanh/tím |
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
- **Splash:** nền `#0B0C1C`, mark 128 px, fade + scale 0.96→1 trong 600 ms.
- **Tài liệu:** mark trên nền trắng; dark mode dùng bản trắng.
- **Favicon/web:** mark 32/16 px, bỏ chi tiết nhỏ nếu < 24 px.

## 7. Giọng điệu

- Tên thương hiệu luôn viết **SparkDrop** (một từ, D hoa).
- Tagline: **Fast · Private · Local** (EN), **Nhanh · Riêng tư · Cục bộ** (VI).
- Không dùng "Spark Drop", "SPARKDROP" trong nội dung người dùng; mã nguồn dùng
  `sparkdrop`.
