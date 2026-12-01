# Meshgate — Brand & Logo

## 1. Ý tưởng

Logo là một **lục giác bo mềm** — hình khối của một node mạng, vừa kín vừa mở — chứa **bốn node liên kết quanh một tâm sáng**. Bốn node đại diện cho bốn nền tảng (Windows, macOS, Android, iOS); tâm sáng là thiết bị bạn đang cầm; các đường nối là kết nối trực tiếp, không qua cloud.

- Lục giác: "gate" — cổng vào mạng nội bộ, đồng thời là silhouette của một con chip.
- Dải màu tím → xanh dương → aqua → mint: dữ liệu lan toả trong mạng nội bộ, chuyển động từ lõi ra biên.
- Mesh mint phát sáng: các thiết bị đang kết nối; tâm trắng là thiết bị bạn đang cầm.
- Hình học bo góc, gradient mềm, viền sáng và bóng đổ ambient: ngôn ngữ của các app Microsoft hiện đại (Fluent 2), nhưng không sao chép.

Không có chữ trong mark. Mark phải đọc được ở 16 px (favicon) và 1024 px (store icon).

## 2. Tài sản

| Tệp | Mục đích |
|---|---|
| `assets/branding/logo-mark.svg` | Mark chính, nền sáng |
| `assets/branding/logo-mark-dark.svg` | Mark trên nền tối |
| `assets/branding/logo-wordmark.svg` | Lockup ngang, nền sáng |
| `assets/branding/logo-wordmark-dark.svg` | Lockup ngang, nền tối |
| `assets/branding/app-icon.svg` / `app-icon-1024.png` | App icon, store |
| `assets/branding/logo-mark.png` | PNG 512 cho tài liệu |
| `tools/branding/generate.mjs` | Sinh lại toàn bộ SVG từ một nguồn |
| `tools/branding/rasterize.mjs` | Xuất PNG và làm mới icon của mọi nền tảng |

Chạy lại: `node tools/branding/generate.mjs && node tools/branding/rasterize.mjs` (cần ImageMagick 7; xem `tools/branding/README.md`).

## 3. Màu

| Vai trò | Hex | Ghi chú |
|---|---|---|
| Violet (đỉnh tile) | `#4A30CC` | Điểm bắt đầu của dải màu |
| Indigo | `#2B2D6E` | Chữ wordmark, CTA, nền tối |
| Azure | `#1E88D8` | Giữa dải màu |
| Aqua | `#23C7C7` | Chuyển tiếp sang mint |
| Teal (nhấn) | `#35E0C5` | Cuối dải màu, mesh, trạng thái kết nối, focus |
| Mint sáng | `#8CF6E5` | Node mesh |
| Trắng sữa | `#EAFFFB` | Tâm node |
| Nền tối | `#0B0C1C` | App dark |

Dải màu của tile là một gradient tuyến tính cố định từ violet (`#4A30CC`) qua indigo/azure/aqua tới teal (`#35E0C5`). Không đổi thứ tự, không thêm màu nóng. Trên nền ảnh phức tạp, đặt mark trong một khối nền `#0B0C1C` hoặc `#FFFFFF` bo 28 px.

## 4. Khoảng trống an toàn

Đơn vị `x` = chiều cao một cạnh lục giác / 6.

- Khoảng trống tối thiểu quanh mark: `1x` mỗi phía.
- Lockup ngang: khoảng cách giữa mark và chữ = `1.5x`; không đặt chữ sát cạnh.
- Kích thước tối thiểu: mark 16 px (số), 24 px (màn hình); wordmark rộng 120 px.
- App icon: mark chiếm ~60% diện tích, không thêm chữ.

## 5. Nên / Không nên

| Nên | Không nên |
|---|---|
| Dùng SVG gốc, scale theo tỉ lệ | Kéo giãn, bóp méo |
| Đặt trên nền tương phản cao | Đặt trên ảnh không có lớp phủ |
| Dùng bản dark trên nền tối | Đổi màu mesh sang đỏ/cam |
| Giữ nguyên gradient, viền sáng và bóng ambient mềm | Thêm bóng cứng, bevel, outline ngoài |
| Dùng mark một mình khi đã nhận diện | Xoay, nghiêng, lật mark |
| Wordmark chữ "Meshgate" liền | Viết "MeshGate", "MESHGATE" trong lockup chính |

## 6. Ứng dụng

- **Windows/macOS icon:** `app-icon-1024.png` → `app_icon.ico` / `app_icon_*.png` (bo góc do hệ điều hành xử lý; asset đã có nền sáng bo 224 px và mark chiếm ~75%).
- **Android:** `ic_launcher.png` raster từ `app-icon-1024.png` cho 5 mật độ; nền sáng, mark ở giữa, an toàn trong safe zone 66%.
- **iOS:** asset 1024 không alpha; nền đã đặc.
- **Splash:** nền `#0B0C1C`, mark 128 px, fade + scale 0.96→1 trong 600 ms.
- **Tài liệu:** wordmark trên nền trắng; dark mode dùng bản dark.
- **Favicon/web:** mark 32/16 px, bỏ viền sáng nếu < 24 px.

## 7. Giọng điệu

- Tên thương hiệu luôn viết **Meshgate** (một từ, M hoa).
- Tagline: **Fast · Private · Local** (EN), **Nhanh · Riêng tư · Cục bộ** (VI).
- Không dùng "Mesh Gate", "MeshGate", "meshgate" trong nội dung người dùng; mã nguồn dùng `meshgate`.
