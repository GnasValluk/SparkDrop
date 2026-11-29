# Meshgate — Kế hoạch UI/UX

> Trạng thái: **v1.0 — nền tảng thiết kế đã chốt**, chi tiết màn hình sẽ được tinh chỉnh trong M6.
> Phạm vi: Windows, macOS, Android, iOS. Tài liệu này là nguồn sự thật cho thiết kế giao diện.
> Liên quan: [`brand.md`](brand.md) · [`design-tokens.md`](design-tokens.md) · [`plan.md`](../plan.md)

---

## 1. Định hướng

### 1.1 Sản phẩm

Meshgate truyền file trực tiếp giữa các thiết bị trong cùng mạng nội bộ. Người dùng không cần tài khoản, không cần cloud, không chờ upload. Giá trị cốt lõi:

**Nhanh · Riêng tư · Cục bộ.**

### 1.2 Cảm giác thương hiệu

| Thuộc tính | Cách thể hiện |
|---|---|
| **Chính xác** | Lưới 4pt, số liệu tabular, đường nét hình học, không trang trí thừa |
| **Đáng tin** | Fingerprint và trạng thái mã hóa luôn nhìn thấy được; không giấu bước xác nhận |
| **Yên tĩnh** | Nền tối sâu, tương phản có kiểm soát, chuyển động chậm rãi đúng lúc |
| **Sống** | Thiết bị xuất hiện/biến mất có nhịp; tiến độ là một vật thể đang chuyển động |
| **Cao cấp** | Chất liệu mềm (glass có kiểm soát), bóng đổ nhiều lớp, viền sáng 1px |

Tham chiếu thị giác: Fluent 2 (Microsoft) về độ sâu và hình khối mềm; Linear về mật độ thông tin; Arc về cảm giác "công cụ riêng tư". Không sao chép trực tiếp.

### 1.3 Nguyên tắc thiết kế

1. **Mạng lưới là nhân vật chính.** Thiết bị gần đó phải cảm thấy "đang sống", không phải một danh sách tĩnh.
2. **Chuyển động để giải thích.** Mỗi animation trả lời "cái gì vừa xảy ra" hoặc "cái gì đang chờ". Không có animation chỉ để đẹp.
3. **Tức thì trước, chính xác sau.** UI phản hồi trong 100 ms; số liệu thật cập nhật sau bằng tween mượt.
4. **Tin cậy phải nhìn thấy.** Mã hóa, fingerprint, mã SAS không bị giấu trong menu phụ.
5. **Không cấu hình là mặc định.** Người mới gửi file trong 2 cú nhấp; người dùng nâng cao mở "Tùy chọn nâng cao".

---

## 2. Hệ thống thị giác

### 2.1 Màu

Màu gốc: **Indigo `#2B2D6E`** và **Teal `#35E0C5`**. Teal là màu của "kết nối đang hoạt động", không dùng làm màu chữ trên nền sáng.

#### Thang màu thương hiệu

| Token | Hex | Dùng cho |
|---|---|---|
| `indigo/50` | `#EEF0FA` | Nền nhấn rất nhẹ |
| `indigo/100` | `#DDE0F4` | Chip, selected row |
| `indigo/200` | `#BFC4E8` | Viền |
| `indigo/300` | `#949BD6` | Icon phụ |
| `indigo/400` | `#6A72C2` | Hover trên tối |
| `indigo/500` | `#4A50A8` | Nhấn phụ |
| `indigo/600` | `#3A3E93` | Gradient |
| `indigo/700` | `#2B2D6E` | **Brand** |
| `indigo/800` | `#22245A` | Nền dark |
| `indigo/900` | `#191B45` | Nền dark sâu |
| `indigo/950` | `#0E0F26` | Canvas dark |
| `teal/50` | `#E8FFFB` | Nền nhấn |
| `teal/100` | `#C9FFF7` | Glow nhẹ |
| `teal/200` | `#96F8EA` | Disabled |
| `teal/300` | `#6BF2DC` | Gradient đầu |
| `teal/400` | `#35E0C5` | **Brand accent** |
| `teal/500` | `#1CC7AE` | Hover |
| `teal/600` | `#0EA48F` | Icon/chữ trên nền sáng |
| `teal/700` | `#0B7F70` | Chữ trên nền sáng |
| `teal/800` | `#0A6157` | Viền dark |
| `teal/900` | `#08463F` | Nền nhấn dark |

#### Màu ngữ nghĩa

| Token | Light | Dark | Ghi chú |
|---|---|---|---|
| `success` | `#0E9E6B` | `#3DDC97` | Hoàn tất, đã xác minh |
| `warning` | `#B26A00` | `#FFB020` | Cảnh báo, sắp hết chỗ |
| `danger` | `#D92D4B` | `#FF6B81` | Hủy, lỗi |
| `info` | `#2563EB` | `#6EA8FF` | Thông tin |
| `focus` | `#0EA48F` | `#35E0C5` | Vòng focus, 2px |

#### Nền và bề mặt

| Token | Light | Dark |
|---|---|---|
| `canvas` | `#F6F7FC` | `#0B0C1C` |
| `surface` | `#FFFFFF` | `#12142B` |
| `surface-raised` | `#FFFFFF` | `#191C3A` |
| `surface-sunken` | `#EEF0F8` | `#080915` |
| `border` | `#E2E5F1` | `#262A4D` |
| `border-strong` | `#C9CDE3` | `#343966` |
| `text-primary` | `#0F1130` | `#F4F6FF` |
| `text-secondary` | `#5B5F95` | `#A9AEDB` |
| `text-tertiary` | `#8A8EB8` | `#767BA8` |

#### Gradient

| Tên | Công thức | Dùng cho |
|---|---|---|
| `aurora` | 135°, `#2B2D6E` → `#35E0C5` | Hero, vòng tiến độ, CTA duy nhất mỗi màn |
| `aurora-soft` | 135°, `indigo/700` 0%, `#3F4BA8` 55%, `teal/400` 100% | Nền thẻ nổi bật |
| `glow-teal` | Radial, `teal/400` 28% → 0% | Halo sau logo/thiết bị đang kết nối |
| `scrim` | Đen 48% + blur 24 | Modal, sheet |

**Quy tắc:** tối đa một vùng gradient lớn trên mỗi màn hình. Không dùng gradient cho chữ dài. Không đặt teal `#35E0C5` làm màu chữ trên nền trắng (tương phản ~1.7:1).

### 2.2 Typography

Font UI: **Inter Variable** (nhúng trong app). Fallback: `Segoe UI Variable` (Windows), `SF Pro Text` (Apple), `Roboto` (Android).
Font số liệu: **JetBrains Mono** cho tốc độ, ETA, fingerprint — tạo cảm giác "thiết bị đo".

| Token | Size / Line | Weight | Tracking | Dùng |
|---|---|---|---|---|
| `display` | 56 / 64 | 600 | -1.5 | Onboarding, hero |
| `h1` | 40 / 48 | 600 | -1.0 | Tiêu đề màn hình |
| `h2` | 32 / 40 | 600 | -0.6 | Section lớn |
| `h3` | 24 / 32 | 600 | -0.3 | Card tiêu đề |
| `title` | 20 / 28 | 600 | -0.2 | Dialog, list header |
| `body-lg` | 17 / 26 | 400 | 0 | Nội dung chính |
| `body` | 15 / 22 | 400 | 0 | Mặc định |
| `body-sm` | 13 / 18 | 450 | 0.1 | Phụ, metadata |
| `caption` | 11 / 16 | 500 | 0.3 | Nhãn nhỏ, uppercase |
| `mono` | 13 / 18 | 500 | 0 | Số liệu, fingerprint |

Số liệu dùng `font-feature-settings: "tnum"` (tabular figures) để không nhảy layout khi tăng giảm.

### 2.3 Khoảng cách, bán kính, độ sâu

- **Lưới:** 4 pt. Thang: `4, 8, 12, 16, 20, 24, 32, 40, 48, 64, 80, 96`.
- **Bán kính:** `6` (chip nhỏ), `10` (input), `14` (button), `20` (card), `28` (sheet/dialog), `999` (pill).
- **Bóng đổ:** 3 lớp, không bao giờ dùng một bóng đen đậm.
  - `e1`: `0 1 2 rgba(16,18,48,.06), 0 2 8 rgba(16,18,48,.05)`
  - `e2`: `0 2 6 rgba(16,18,48,.07), 0 10 24 rgba(16,18,48,.08)`
  - `e3`: `0 8 20 rgba(16,18,48,.10), 0 24 56 rgba(16,18,48,.16)`
  - Dark theme: thay bóng bằng `1px border #262A4D` + `inset 0 1px 0 rgba(255,255,255,.04)`.
- **Glass:** chỉ cho thanh nổi, command palette, modal header. `blur 24`, nền `surface @ 72%`, viền `white @ 8%`.

### 2.4 Iconography

- Bộ chính: **Material Symbols Rounded** (có sẵn trong Flutter), weight 400, optical size 24.
- Nét 1.5–1.75 px ở 24 px; không trộn icon filled và outlined trong cùng một cấp bậc.
- Icon trạng thái thiết bị: laptop, phone, tablet — luôn kèm nhãn nền tảng.
- Logo mark dùng làm glyph "mesh" cho trạng thái kết nối.

---

## 3. Hệ thống chuyển động

### 3.1 Token

| Token | Giá trị | Dùng |
|---|---|---|
| `motion/instant` | 90 ms | Màu hover, ripple |
| `motion/fast` | 160 ms | Icon, tooltip, chip |
| `motion/base` | 220 ms | Hover card, expand |
| `motion/slow` | 320 ms | Sheet, dialog, panel |
| `motion/page` | 420 ms | Chuyển màn hình |
| `motion/hero` | 640 ms | Logo, radar, tiến độ lớn |
| `motion/celebrate` | 900 ms | Hoàn tất |

| Curve | Cubic bezier | Dùng |
|---|---|---|
| `standard` | `(0.2, 0, 0, 1)` | Mặc định |
| `decelerate` | `(0, 0, 0, 1)` | Vật thể đi vào |
| `accelerate` | `(0.3, 0, 1, 1)` | Vật thể đi ra |
| `emphasized` | `(0.05, 0.7, 0.1, 1)` | Hero, page transition |
| `spring` | stiffness 180, damping 22, mass 1 | Card xuất hiện, kéo thả |

Stagger: 40 ms/item, tối đa 6 item (240 ms tổng). Không stagger danh sách dài.

### 3.2 Ngôn ngữ chuyển động theo ngữ cảnh

| Ngữ cảnh | Chuyển động |
|---|---|
| **Khởi động** | Nền tối → logo lục giác vẽ nét 480 ms → các node bật lên 40 ms so le → wordmark fade 12 px. Tổng ≤ 900 ms, có thể bỏ qua khi mở nhanh. |
| **Điều hướng tab** | Shared-axis X: nội dung cũ trượt −24 px + fade, nội dung mới từ +24 px; 320 ms `emphasized`. |
| **Mở chi tiết thiết bị** | Container transform: card phình thành trang chi tiết, 420 ms; nội dung bên trong fade theo 60 ms trễ. |
| **Modal / sheet** | Scrim fade 160 ms; sheet trượt lên 320 ms `decelerate`; đóng 220 ms `accelerate`. |
| **Thiết bị xuất hiện** | Radar pulse từ tâm; card scale 0.96→1 + fade, spring, stagger 40 ms. |
| **Thiết bị biến mất** | Fade + scale 0.98, 220 ms; không để lại khoảng trống (layout animate). |
| **Kéo-thả file** | Vùng thả phình 8 px, viền dash xoay chậm 12 s/vòng, glow teal theo con trỏ, snap 180 ms khi thả. |
| **Tiến độ** | Vòng kép: cung ngoài = tổng phiên, cung trong = file hiện tại; gradient aurora xoay 8 s/vòng khi đang chạy; dừng xoay khi pause. Số byte tween 220 ms. |
| **Tốc độ** | Sparkline 60 điểm, cập nhật 2 Hz, path morph 300 ms; trục không nhảy. |
| **Hoàn tất** | Checkmark vẽ 420 ms, vòng sáng lan 1 lần, particle teal 6–10 hạt 900 ms; không confetti toàn màn hình. |
| **Lỗi** | Rung ngang 3 × 6 px, 60 ms mỗi lần; icon đổi màu 160 ms; không rung nếu reduced motion. |
| **Skeleton** | Shimmer 1.4 s, gradient 8% → 16% → 8%, chỉ trên vùng đang tải. |
| **Hover (desktop)** | Nâng 1 px + shadow e1→e2, 160 ms; cursor pointer chỉ trên phần tử bấm được. |
| **Press** | Scale 0.98, 90 ms; nhả spring về 1 trong 180 ms. |

### 3.3 Hiệu năng và khả năng tiếp cận chuyển động

- Chỉ animate `transform`, `opacity`; tránh animate `width/height` trừ layout nhỏ.
- `RepaintBoundary` quanh vòng tiến độ, sparkline, radar.
- Cập nhật tiến độ từ Rust tối đa **10 Hz**; UI tween giữa các mốc để cảm giác 60/120 fps.
- Tôn trọng `MediaQuery.disableAnimations` / `AccessibilityFeatures.reduceMotion`: thay animation lớn bằng fade 120 ms, tắt xoay/particle/rung.
- Không có animation nào chặn thao tác; mọi thứ có thể bấm ngay.

---

## 4. Bố cục và responsive

### 4.1 Breakpoint

| Tên | Chiều rộng | Điều hướng | Lưới nội dung |
|---|---|---|---|
| Compact | < 600 | Bottom nav 5 mục + FAB | 1 cột, padding 16 |
| Medium | 600–1023 | Rail icon 88 px | 2 cột, padding 24 |
| Expanded | 1024–1439 | Rail 264 px + label | 12 cột, max 1200 |
| Large | ≥ 1440 | Rail 264 px, panel phải tùy chọn | 12 cột, max 1320 |

Desktop: kích thước cửa sổ tối thiểu 960 × 640; ghi nhớ vị trí/kích thước. Mobile: safe area, bàn phím không che CTA.

### 4.2 Khung ứng dụng

```
┌──────────────┬─────────────────────────────────────────────┐
│  Rail        │  Top bar: tiêu đề · trạng thái mạng · avatar │
│  ▣ Logo      ├─────────────────────────────────────────────┤
│  ● Gần đây   │                                             │
│  ⇅ Truyền    │              Nội dung màn hình              │
│  ◷ Lịch sử   │                                             │
│  ⌂ Thiết bị  │                                             │
│              │                                             │
│  ⚙ Cài đặt   │                                             │
│  ? Trợ giúp  │                                             │
└──────────────┴─────────────────────────────────────────────┘
```

- Rail có nền `surface`, viền phải 1 px; item active: pill `indigo/50` (light) hoặc `teal/400 @ 12%` (dark) + thanh teal 3 px bên trái.
- Top bar cao 64 px, glass khi cuộn; trạng thái mạng: "Đang tìm thiết bị…" với chấm teal thở 2 s.
- Mobile: AppBar lớn thu gọn khi cuộn (large title collapse), bottom nav có indicator trượt.

### 4.3 Trang chủ (Nearby)

```
Chào buổi tối, Gnas
Máy tính của bạn đang ở trên "Home-5G"          [Đo tốc độ] [Kết nối thủ công]

┌─────────────────────────────┐  ┌──────────────────────────┐
│  Radar / trạng thái quét    │  │  Thả file để gửi        │
│  (vòng sóng, số thiết bị)   │  │  hoặc [Chọn file]        │
└─────────────────────────────┘  └──────────────────────────┘

Thiết bị gần đây (3)                                    [Làm mới]
┌──────────┐ ┌──────────┐ ┌──────────┐
│ Laptop   │ │ Pixel 9  │ │ MacBook  │
│ Windows  │ │ Android  │ │ macOS    │
│ ● Tin cậy│ │ ● Ghép   │ │ ○ Mới    │
└──────────┘ └──────────┘ └──────────┘

Đang truyền (1)  ── thu gọn ──────────────────────────────
```

- Hero chiếm 2/3 chiều cao đầu, radar là SVG/Canvas nhẹ (không dùng ảnh).
- Device card: avatar tròn 48 px (nền gradient theo nền tảng, glyph trắng), tên, nền tảng, badge tin cậy, tín hiệu, menu "…". Hover: nâng + hiện nút "Gửi file".
- Trạng thái rỗng: minh họa lục giác mở nét, câu "Chưa thấy thiết bị nào. Kiểm tra cùng WiFi hoặc kết nối bằng IP." + hai nút.
- Không có thiết bị tin cậy: banner mềm "Ghép đôi để gửi không cần xác nhận".

### 4.4 Trình soạn gửi (Send composer)

- Layout hai cột trên desktop: trái = danh sách mục (virtualized), phải = tóm tắt + đích + tùy chọn.
- Kéo file vào bất kỳ đâu trong cửa sổ → mở composer với animation container transform.
- Mỗi dòng: icon loại file, tên (ellipsis giữa), kích thước, nút xóa; hover hiện checkbox.
- Tổng: số mục, tổng dung lượng (định dạng IEC), ước tính thời gian dựa trên nettest gần nhất.
- CTA "Gửi tới Laptop" là nút gradient duy nhất; disabled khi chưa chọn đích.
- Tùy chọn nâng cao trong expandable: nén, số luồng, xác minh sau khi gửi, giữ mtime.

### 4.5 Hộp thoại nhận (Incoming offer)

Thứ tự thông tin: **ai gửi → gửi gì → an toàn không → lưu ở đâu → quyết định**.

- Avatar + tên thiết bị + fingerprint rút gọn (8 ký tự, mono).
- Mã SAS 6 số, nhóm `123 456`, font mono 32 px, căn giữa, nền `surface-sunken`; có nút "Sao chép".
- Tóm tắt: "12 mục · 3,4 GB · đang quét…" (cập nhật dần).
- Thư mục lưu: đường dẫn rút gọn + "Thay đổi"; chính sách trùng tên (segmented).
- Checkbox "Tin cậy thiết bị này" (mặc định tắt).
- Nút chính "Chấp nhận", phụ "Từ chối". Không tự đóng khi bấm ngoài.
- Animation: sheet trượt lên, SAS fade-in sau 80 ms, các con số đếm lên khi manifest đến.

### 4.6 Truyền (Transfers)

- Mỗi phiên là một card lớn: vòng tiến độ 64 px, tên thiết bị, trạng thái, tốc độ, ETA, nút pause/cancel.
- Mở rộng: danh sách file ảo hóa, trạng thái từng file, lỗi; tab "Tổng quan / Tệp / Nhật ký".
- Thanh tiến độ tổng ở đáy cửa sổ (desktop) hoặc trong bottom sheet (mobile) khi đang ở màn khác.
- Pause: vòng dừng xoay, màu chuyển `warning`, số liệu làm mờ 40%.
- Mất kết nối: banner "Đang kết nối lại… (2/5)" với backoff đếm ngược; không đổi sang màn lỗi.
- Hoàn tất: checkmark + "Đã xác minh BLAKE3" + nút "Mở thư mục".

### 4.7 Lịch sử

- Nhóm theo ngày ("Hôm nay", "Hôm qua", "12 thg 11"), sticky header.
- Dòng: chiều gửi/nhận, thiết bị, số file, dung lượng, thời lượng, kết quả; phiên dở dang có nút "Tiếp tục" nổi bật.
- Bộ lọc segmented: Tất cả / Đã gửi / Đã nhận / Dở dang.
- Empty state có CTA quay về Trang chủ.

### 4.8 Thiết bị

- Hai nhóm: "Tin cậy" và "Đã thấy gần đây".
- Chi tiết: avatar lớn, tên có thể sửa, nền tảng, fingerprint đầy đủ (mono, nhóm 4), lần cuối thấy, nút "Quên thiết bị" (danger, xác nhận).
- Ghép đôi: luồng 3 bước có progress; PIN 6 ô tự chuyển focus, dán được, rung khi sai; tab QR với khung quét có góc bo teal và line scan.

### 4.9 Cài đặt

Nhóm: **Chung** (tên thiết bị, ngôn ngữ, khởi động cùng hệ thống), **Truyền** (thư mục nhận, tự động nhận, chính sách trùng tên, số luồng, nén, xác minh), **Bảo mật** (thiết bị tin cậy, xóa dữ liệu phiên), **Giao diện** (sáng/tối/theo hệ thống, giảm chuyển động, mật độ), **Chẩn đoán** (nettest, log, phiên bản).
Mỗi mục dùng row 56 px, mô tả phụ 13 px; thay đổi áp dụng ngay, không có nút "Lưu".

### 4.10 Chẩn đoán

- Đồng hồ đo tốc độ dạng gauge bán nguyệt, kim và số tween.
- Bảng giao diện mạng: tên, IP, loại, trạng thái.
- Xuất log: nút tạo file `.zip`, hiển thị tiến trình; không chứa nội dung file.

---

## 5. Thành phần (component inventory)

| Nhóm | Thành phần | Ghi chú |
|---|---|---|
| Hành động | Button (primary gradient, secondary, ghost, danger), IconButton, FAB, SplitButton | Primary chỉ 1/màn |
| Nhập liệu | TextField, SearchField, PIN input, Segmented, Switch, Slider, Dropdown, PathPicker | Validate inline, không modal lỗi |
| Hiển thị | Card, DeviceCard, FileRow, StatTile, Badge, Chip, Tooltip, Avatar, Fingerprint | Số liệu tabular |
| Phản hồi | Toast, Banner, InlineError, EmptyState, Skeleton, ProgressRing, ProgressBar, SpeedSparkline | Toast 4 s, có action |
| Lớp phủ | Dialog, BottomSheet, CommandPalette (desktop), ContextMenu | Focus trap, Esc đóng |
| Chuyển động | FadeSlide, StaggerList, SharedAxis, ContainerTransform, PulseRadar, CheckDraw | Dùng lại, không viết mới mỗi màn |

Tất cả component nằm trong `app/lib/core/widgets/` và có preview/test riêng. Không hard-code màu trong feature.

---

## 6. Trạng thái và nội dung

### 6.1 Ma trận trạng thái mỗi màn hình

| Trạng thái | Yêu cầu |
|---|---|
| Loading lần đầu | Skeleton đúng hình dạng nội dung, không spinner toàn màn |
| Rỗng | Minh họa + 1 câu giải thích + 1 hành động chính |
| Lỗi | Nói rõ chuyện gì, giữ dữ liệu, nút "Thử lại"; không mã lỗi trần |
| Offline / mất mạng | Banner mềm, app vẫn dùng được phần cục bộ |
| Không có quyền | Giải thích + nút mở cài đặt hệ điều hành |
| Đang truyền | UI không giật; hoạt ảnh có thể tạm dừng khi cửa sổ mất focus (tiết kiệm pin) |

### 6.2 Giọng văn

- Tiếng Việt tự nhiên, xưng "bạn", không dùng "quý khách".
- Câu ngắn, động từ chủ động: "Gửi 12 tệp tới Laptop", không "Tiến hành gửi tệp tin".
- Lỗi nêu cách xử lý: "Không đủ dung lượng. Cần thêm 2,1 GB. Chọn thư mục khác."
- Đơn vị: `KB/MB/GB` (thập phân) cho dung lượng hiển thị, `KiB` trong tài liệu kỹ thuật; tốc độ `MB/s`; thời gian `~2 phút`.
- i18n: `vi` mặc định, `en` đầy đủ; chuỗi trong `lib/l10n/`, không nối chuỗi.

---

## 7. Khả năng tiếp cận

- Chuẩn **WCAG 2.2 AA**: chữ thường ≥ 4.5:1, chữ lớn ≥ 3:1, viền focus 3:1.
- Focus ring 2 px `teal/600` (light) / `teal/400` (dark), offset 2 px; không bao giờ `outline: none` mà không thay thế.
- Toàn bộ chức năng dùng được bằng bàn phím. Phím tắt desktop:
  - `Ctrl/Cmd + O` chọn file · `Ctrl/Cmd + K` command palette · `Ctrl/Cmd + ,` cài đặt
  - `Space` pause/resume phiên đang chọn · `Esc` đóng lớp phủ · `Delete` xóa mục
- Hit target tối thiểu 44 × 44 (mobile), 32 × 32 (desktop chuột).
- `Semantics` cho tiến độ: "Đã gửi 42%, 1,2 GB trên 2,8 GB, còn khoảng 30 giây".
- Hỗ trợ 200% cỡ chữ, không cắt nhãn; layout chuyển sang cột.
- Reduced motion: xem 3.3. Không tự phát âm thanh; haptic chỉ khi hoàn tất và có thể tắt.
- Màu không phải tín hiệu duy nhất: trạng thái luôn có icon + nhãn.

---

## 8. Nền tảng cụ thể

### Windows / macOS
- Custom title bar (Windows) với drag region, nút thu nhỏ/phóng to/đóng; macOS dùng traffic lights gốc, ẩn title.
- Menu native: File, Edit, View, Window, Help; menu ngữ cảnh trên file/device.
- Kéo-thả từ Explorer/Finder; mở file bằng double click (không tự mở sau khi nhận).
- Tray/menu bar: trạng thái, "Nhận file", "Mở Meshgate", "Thoát"; chạy nền có thông báo rõ.

### Android
- Material 3 nền tảng nhưng dùng token riêng; edge-to-edge, thanh điều hướng trong suốt.
- Bottom nav + FAB "Gửi"; predictive back; haptics nhẹ.
- Foreground service notification dùng layout chuẩn, có pause/cancel.
- Chọn thư mục qua SAF, hiển thị tên thân thiện thay URI.

### iOS
- Navigation bar trong suốt, large title; swipe-back; sheet native cho hộp thoại nhận.
- Dynamic Island/notification khi có offer (nếu được cấp quyền).
- Tôn trọng safe area và keyboard avoidance; không dùng Material ripple.

---

## 9. Kế hoạch triển khai UI

| Mốc | Phạm vi | Tiêu chí xong |
|---|---|---|
| **U0 — Nền** | Token, theme sáng/tối, typography, widget cơ bản, khung điều hướng responsive, logo | Chạy Windows + Android; không hard-code màu; analyze sạch |
| **U1 — Trang chủ** | Radar, device grid, drop zone, empty/loading, command palette | 60 fps khi radar + 20 card; drag-drop mở composer |
| **U2 — Gửi/nhận** | Composer, offer dialog, PIN/QR, chọn thư mục | Luồng gửi 2 nhấp; SAS hiển thị đúng; keyboard-only được |
| **U3 — Truyền** | Progress ring, sparkline, pause/resume, banner reconnect, hoàn tất | Không giật khi 10 Hz event; reduced motion đúng |
| **U4 — Lịch sử/thiết bị/cài đặt** | Danh sách, chi tiết, cài đặt, chẩn đoán | Mọi trạng thái rỗng/lỗi có thiết kế |
| **U5 — Đánh bóng** | Micro-interaction, sound/haptic, onboarding, a11y audit, screenshot store | WCAG AA; motion review; bộ ảnh store |

Ước lượng: U0–U2 nằm trong M6 (3 tuần), U3–U5 rải trong M7–M10.

---

## 10. Tiêu chí nghiệm thu giao diện

- [ ] Không có màn hình nào dùng màu ngoài token.
- [ ] Mọi thao tác có phản hồi trong ≤ 100 ms.
- [ ] Không có jank > 16 ms trong lúc truyền B2 (đo bằng DevTools).
- [ ] Mọi màn hình có đủ 6 trạng thái ở 6.1.
- [ ] Điều hướng bằng bàn phím hoàn chỉnh trên desktop.
- [ ] Reduced motion và 200% text không làm vỡ layout.
- [ ] Ảnh chụp store: 1 ảnh hero, 4 ảnh tính năng, 1 ảnh bảo mật, cho cả 4 nền tảng.
- [ ] Logo và màu hiển thị đúng trên nền sáng/tối, khoảng trống an toàn đúng chuẩn.

---

## 11. Việc cần chốt tiếp

1. Bộ font: nhúng Inter + JetBrains Mono (cần tải và kiểm tra license OFL).
2. Minh họa onboarding: dùng hình học/logo động thay vì ảnh chụp thiết bị.
3. Tên gọi tiếng Việt của "Nearby" ("Gần đây"), "Transfers" ("Truyền"), "Devices" ("Thiết bị").
4. Có/không chế độ "compact density" cho desktop (đề xuất: có, trong Cài đặt → Giao diện).
5. Command palette ở v1 hay v1.1 (đề xuất: v1.1, nhưng chừa chỗ trong kiến trúc).
