# SparkDrop — Kế hoạch UI/UX

> Trạng thái: **v2.0 — giao diện phẳng, không gradient**.
> Phạm vi đã kiểm chứng: Windows (build + widget test) và Android (M7, chưa
> kiểm thử lại sau thay đổi giao diện này). macOS/iOS vẫn tạm hoãn.
> Liên quan: [`brand.md`](brand.md) · [`plan.md`](../plan.md)

---

## 1. Định hướng

SparkDrop truyền file trực tiếp trong mạng nội bộ: **Nhanh · Riêng tư · Cục bộ**.

Giao diện v2 được thiết kế lại từ phản hồi thực tế: bố cục cũ dùng hero radar
lớn, lưới thiết bị cố định chiều cao, nhiều gradient và logo raster bị răng cưa.
Bản mới đặt nội dung lên trước, dùng bề mặt phẳng, viền 1 px và một điểm nhấn
thương hiệu duy nhất.

### Nguyên tắc

1. **Một hành động chính mỗi màn hình.** Trang chủ là gửi file; các màn khác chỉ
   hỗ trợ hành động đó.
2. **Phẳng và rõ.** Không gradient, không glass, không glow lớn. Phân cấp bằng
   màu nền, viền và khoảng trắng.
3. **Không tràn bố cục.** Mọi hàng có thể xuống dòng; mọi trang có gutter và
   chiều rộng tối đa thống nhất.
4. **Chuyển động có mục đích.** Chỉ dùng để giải thích thay đổi trạng thái, tôn
   trọng `disableAnimations`.
5. **Tin cậy nhìn thấy được.** TLS, fingerprint, trạng thái thiết bị luôn có
   nhãn, không chỉ dựa vào màu.

---

## 2. Màu

Không dùng gradient ở bất kỳ đâu. Theme sáng dùng cam tươi `#FF6A1A` cho nền nút
hành động chính với chữ nâu đen `#241200`; cam đậm `#D64000` dành cho chữ, icon
và link cần tương phản. Nền sáng gần trắng, không ngả beige, để cam trông sạch.
Theme tối vẫn dùng **trắng** làm màu hành động chính.

### Theme sáng

| Token | Hex | Dùng cho |
|---|---|---|
| `canvas` | `#FCFBFA` | Nền ứng dụng (gần trắng, ấm rất nhẹ) |
| `surface` | `#FFFFFF` | Card, rail, top bar |
| `surfaceSunken` | `#F6F3F1` | Input, segmented, nút phụ |
| `border` | `#EDE8E4` | Viền 1 px |
| `borderStrong` | `#DCD3CC` | Hover, viền nhấn |
| `textPrimary` | `#1A1A19` | Chữ chính |
| `textSecondary` | `#62625C` | Chữ phụ |
| `textTertiary` | `#8C8C85` | Metadata |
| `primary` | `#FF6A1A` | Nền nút chính, switch, focus ring |
| `onPrimary` | `#241200` | Chữ/icon trên nền cam (AA) |
| `brand` | `#FF6A1A` | Logo |
| `accentText` | `#D64000` | Link/nhấn đạt WCAG AA |

### Theme tối

| Token | Hex | Dùng cho |
|---|---|---|
| `canvas` | `#0B0B0C` | Nền ứng dụng |
| `surface` | `#131314` | Card, rail |
| `surfaceRaised` | `#1A1A1C` | Dialog, menu |
| `surfaceSunken` | `#080809` | Input, segmented |
| `border` | `#262628` | Viền 1 px |
| `borderStrong` | `#3A3A3D` | Hover |
| `textPrimary` | `#F4F4F1` | Chữ chính |
| `textSecondary` | `#A5A59E` | Chữ phụ |
| `textTertiary` | `#6F6F68` | Metadata |
| `primary` | `#F4F4F1` | **Hành động chính màu trắng** |
| `onPrimary` | `#0B0B0C` | Chữ trên nút trắng |
| `brand` | `#F4F4F1` | Logo trắng |

Màu trạng thái: success `#127A57` / `#5CD6A4`, warning `#9A5B00` / `#E8B45A`,
danger `#C02A3C` / `#FF7C87`. Trạng thái luôn kèm icon hoặc nhãn.

---

## 3. Typography

- UI: **Inter Variable**; số liệu: **JetBrains Mono** với tabular figures.
- Thang chính: display 52/60, 42/50, 36/44; headline 34/42, 28/36, 22/30;
  title 19/26, 16/23, 14.5/21; body 16/25, 15/22, 13/18; label 14/20, 12/16,
  11/16; mono 13/1.4.
- Weight 400/500/600 qua `fontVariations`; tracking âm nhẹ cho tiêu đề lớn.
- Không hard-code màu trong `features/`; đọc `SparkPalette.of(context)`.

---

## 4. Khoảng cách, bán kính, độ sâu

- Lưới 4 pt: `4, 8, 12, 16, 20, 24, 32, 40, 48`.
- Gutter responsive: 16 (<600), 24 (600–999), 32 (≥1000).
- `maxContent = 1120`, form/settings hẹp hơn (`760`/`900`).
- Bán kính: 4, 8, 10, 14, 18, 999 (pill).
- Bóng đổ chỉ dùng cho hover ở theme sáng (`e1`, `e2`). Theme tối phân cấp
  hoàn toàn bằng viền và nền; không đổ bóng đen.

---

## 5. Logo

- Nguồn hình học: `app/assets/logo/logo_mark.svg`.
- UI vẽ lại bằng `CustomPainter` trong `core/widgets/spark_logo.dart`: quả cầu,
  ba dải cung, sao bốn cánh ngoài và sao rỗng trong. Không scale PNG/GIF nên
  không còn răng cưa ở 16–48 px.
- Theme sáng: cam thương hiệu. Theme tối: trắng.
- Animation: sao trung tâm nhấp nhô 3,5% và một vòng mảnh lan ra, chu kỳ 2,6 s.
  Không xoay hoặc biến dạng mark. Tắt hoàn toàn khi giảm chuyển động.
- Wordmark dùng Inter 600, không viết "Spark Drop".

---

## 6. Chuyển động

| Token | Giá trị | Dùng |
|---|---|---|
| `instant` | 80 ms | Màu hover, ripple |
| `fast` | 140 ms | Icon, tooltip, chip |
| `base` | 200 ms | Hover card, rail |
| `slow` | 280 ms | Dialog, panel |
| `page` | 320 ms | Chuyển màn hình |
| `hero` | 560 ms | Logo, tiến trình lớn |
| `celebrate` | 800 ms | Hoàn tất |

Curve: `standard (0.2,0,0,1)`, `decelerate (0,0,0,1)`,
`accelerate (0.3,0,1,1)`, `emphasized (0.05,0.7,0.1,1)`.

- Stagger tối đa 6 item, 30–40 ms/item.
- Chỉ animate `transform` và `opacity`; `RepaintBoundary` cho logo, vòng tiến
  độ và sparkline.
- `MediaQuery.disableAnimations` (hoặc cài đặt Giảm chuyển động) tắt loop,
  pulse và particle; chuyển sang fade ngắn.

---

## 7. Bố cục responsive

| Chiều rộng | Điều hướng | Nội dung |
|---|---|---|
| `< 600` | Bottom navigation 5 mục | 1 cột, gutter 16 |
| `600–939` | Top bar gọn, không rail | 1 cột rộng, gutter 24 |
| `940–1179` | Rail icon 72 px | 1 cột, gutter 24 |
| `≥ 1180` | Rail đầy đủ 248 px | Tối đa 1120, gutter 32 |

- `PageScroll` sở hữu gutter, max width và scroll cho mọi màn cấp trang.
- `PageHeader` và `SectionHeader` tự xếp dọc khi hẹp; không đặt `Row` không
  `Expanded` cạnh nút.
- Trang chủ: drop zone phẳng; lưới thiết bị dùng `Wrap` 1/2/3 cột tại
  `<640`, `≥640`, `≥980`; không còn hero radar.
- Send: hai cột từ 900 px; dưới 900 px xếp dọc. Dialog chọn đích cuộn được.
- Settings: hàng cài đặt chuyển trailing xuống dưới khi <500 px.
- History/Devices: hàng chuyển sang bố cục dọc khi <600–620 px.
- Diagnostics: gauge co theo bề rộng card; bảng interface ellipsis.
- Trạng thái rỗng: khi mọi mục của trang đều rỗng, chỉ hiển thị **một** khối
  `EmptyState`; nếu chỉ một mục rỗng thì dùng một dòng mô tả mờ dưới tiêu đề
  mục, không lặp lại khối rỗng lớn.
- Top bar desktop canh nội dung theo cùng gutter và `maxContent` với
  `PageScroll`, nên tiêu đề thanh trên thẳng hàng với `PageHeader`.

---

## 8. Thành phần

| Nhóm | Thành phần |
|---|---|
| Khung | `AppShell`, `PageScroll`, `PageHeader`, `SectionHeader` |
| Bề mặt | `SparkCard` (phẳng, viền 1 px, hover nhẹ) |
| Hành động | `FilledButton` (primary), `OutlinedButton`, `TextButton`, `IconButton` |
| Trạng thái | `StatusPill`, `PulseDot`, `EmptyState`, `SparkProgressRing`, `SpeedSparkline` |
| Dữ liệu | `DeviceCard`, `TransferCard`, fingerprint mono, badge tin cậy |
| Thương hiệu | `SparkLogo`, `SparkWordmark` |
| Lớp phủ | `AlertDialog` giới hạn 380 px, `PairDeviceDialog`, `ReceiveOfferDialog` |

Không còn `AuroraBackground`, `GradientButton`, `SparkGradients` hay `RadarView`.

---

## 9. Trạng thái màn hình

- **Loading:** spinner nhỏ trong vùng nội dung, không phủ toàn màn.
- **Rỗng:** icon + một câu giải thích + hành động chính.
- **Lỗi:** giữ dữ liệu cũ, banner đỏ có nút thử lại, không hiện mã lỗi trần.
- **Offline:** top bar hiện trạng thái quét; nội dung cục bộ vẫn dùng được.
- **Đang truyền:** tiến độ cập nhật tối đa 10 Hz; pause chuyển màu warning.
- **Hoàn tất:** check + nhãn xác minh; không confetti toàn màn.

---

## 10. Khả năng tiếp cận

- WCAG 2.2 AA: chữ thường ≥ 4.5:1, chữ lớn ≥ 3:1, focus ≥ 3:1.
- Focus ring dùng `palette.focus`, không bỏ outline mà không thay thế.
- Hit target tối thiểu 44 × 44 trên mobile.
- Hỗ trợ 200% cỡ chữ: hàng tự xuống dòng, không cắt nhãn.
- Trạng thái không chỉ dùng màu; luôn có icon/nhãn.
- `Semantics` cho logo và tiến độ.

---

## 11. Tiêu chí nghiệm thu

- [x] Không còn gradient trong mã UI.
- [x] Theme tối dùng primary trắng; theme sáng dùng cam tươi `#FF6A1A` với chữ
  nâu đen trên nền gần trắng.
- [x] Logo vector sắc nét ở 16–48 px, có animation và tôn trọng reduced motion.
- [x] Không còn lưới/hero cố định chiều cao gây tràn.
- [x] `dart format`, `flutter analyze`, `flutter test` sạch.
- [x] `flutter build windows --debug` thành công.
- [ ] Kiểm thử lại APK Android trên máy thật sau thay đổi giao diện.
- [ ] Chụp ảnh store cho Windows/Android.
- [ ] Đo jank khi truyền dữ liệu thật bằng DevTools.
