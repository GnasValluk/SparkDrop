# SparkDrop — Kế hoạch UI/UX

> Trạng thái: **v2.3 — ba tab (Trang chủ · Thiết bị/Tệp · Cài đặt),
> hội thoại tạm thời, media kiểm chứng trên đĩa, card tự responsive**.
> Phạm vi đã kiểm chứng: Windows (build + widget test); Android đã cập nhật mã
> Dart nhưng chưa build/chạy lại APK sau thay đổi giao diện này. macOS/iOS vẫn
> tạm hoãn.
> Liên quan: [`brand.md`](brand.md), [`release-0.1.3-plan.md`](release-0.1.3-plan.md)

---

## 1. Định hướng

SparkDrop là không gian chia sẻ riêng trong mạng nội bộ: gửi file và thư mục,
trò chuyện giữa thiết bị đã ghép đôi, kiểm chứng media trên đĩa, tự chọn tuyến
và giao diện riêng cho đồng hồ — **Nhanh · Riêng tư · Cục bộ**.

Giao diện v2 được thiết kế lại từ phản hồi thực tế: bố cục cũ dùng hero radar
lớn, lưới thiết bị cố định chiều cao, nhiều gradient và logo raster bị răng cưa.
Bản mới đặt nội dung lên trước, dùng bề mặt phẳng, viền 1 px và một điểm nhấn
thương hiệu duy nhất.

### Nguyên tắc

1. **Ba tab, không thừa.** `Trang chủ` (`/`) là bảng điều khiển ngắn: trạng
   thái máy, việc đang chạy, thiết bị gần đây và tệp nhận gần đây. `Thiết bị`
   (`/devices`) giống tab danh sách bạn trong app nhắn tin — danh sách máy và
   luồng hội thoại, chuyển sang segment **Tệp** để xem tệp đã nhận.
   `Cài đặt` (`/settings`) là tab thứ ba. Màn phụ (lịch sử, thiết bị tin cậy,
   kết nối, chẩn đoán) mở từ Cài đặt hoặc từ ngữ cảnh hội thoại.
2. **Gửi file như nhắn tin.** Mỗi thiết bị là một hội thoại; gửi file bằng hành
   động đính kèm (chọn tệp/thư mục/đường dẫn/dán). Lịch sử phiên hiển thị dạng
   bong bóng nhận/gửi/lỗi.
3. **Người nhận quyết định.** File chỉ được nhận khi bên nhận bấm **Nhận**
   trong thẻ yêu cầu ngay trong hội thoại — trừ thiết bị đã ghép đôi tin cậy và
   bật tự động nhận. Từ chối sẽ hủy yêu cầu.
4. **Phiên tạm thời.** **Kết thúc phiên** hủy giao dịch đang chạy, từ chối yêu
   cầu đang chờ và xóa lịch sử của thiết bị đó khỏi SQLite; không giữ lại bản
   ghi sau khi kết thúc.
5. **Tệp nhận nằm ở thư mục công khai.** Mặc định desktop là
   `Downloads/SparkDrop`; Android công bố từ vùng đệm riêng sang
   `Download/SparkDrop` hoặc thư mục SAF người dùng chọn.
6. **Tệp có kiểm chứng.** Mỗi lần nhận xong, Rust lưu tên, đường dẫn,
   kích thước và mtime của từng mục cấp cao nhất vào SQLite; tab Tệp
   hỏi lại Rust trạng thái hiện tại. Mục còn nguyên không hiện nhãn trạng thái;
   mục bị xoá hoặc thay đổi bị gạch ngang và vô hiệu hoá thẻ cùng thao tác mở.
   Flutter không tự đọc tệp để kiểm tra.
7. **Phẳng và rõ.** Không gradient, không glass, không glow lớn. Phân cấp bằng
   màu nền, viền, khoảng trắng và token trong `lib/core/theme/tokens.dart`.
8. **Card tự responsive.** Mỗi card đo bề rộng của chính nó bằng `LayoutBuilder`
   và token `SparkCardSize`/`SparkSizes`, không đoán theo kích thước cửa sổ.
9. **Chuyển động có mục đích.** Chỉ dùng để giải thích thay đổi trạng thái, tôn
   trọng `disableAnimations`.
10. **Tin cậy nhìn thấy được.** TLS, fingerprint, trạng thái thiết bị luôn có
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
- Ba pha `start` → `loop` → `end` dùng chung painter:
  [start](screenshots/logo-start.webp) · [loop](screenshots/logo-loop.webp) ·
  [end](screenshots/logo-end.webp). Welcome chạy `start` rồi tự sang `loop`;
  `end` phát khi rời welcome hoặc khi một phiên truyền hoàn tất.
- Wordmark dùng Inter 600, không viết "Spark Drop".

---

## 6. Chuyển động

| Token | Giá trị | Dùng |
|---|---|---|
| `instant` | 80 ms | Màu hover, ripple |
| `fast` | 140 ms | Icon, tooltip, chip |
| `base` | 200 ms | Hover card, rail |
| `slow` | 280 ms | Dialog, panel |
| `page` | 240 ms | Mở màn phụ (History, Thiết bị tin cậy, Gửi…) |
| `hero` | 560 ms | Logo, tiến trình lớn |
| `celebrate` | 800 ms | Hoàn tất |
| `logoStart` | 1100 ms | Pha start của logo |
| `logoLoop` | 2400 ms | Chu kỳ loop |
| `logoEnd` | 800 ms | Pha end |

Curve: `standard (0.2,0,0,1)`, `decelerate (0,0,0,1)`,
`accelerate (0.3,0,1,1)`, `emphasized (0.05,0.7,0.1,1)`.

- Stagger tối đa 6 item, 30–40 ms/item.
- Chỉ animate `transform` và `opacity`; `RepaintBoundary` cho logo, vòng tiến
  độ và sparkline, và cho từng tab cùng nội dung màn phụ.
- **Tab chuyển tức thời, không cross-fade.** Ba tab là ba branch của
  `StatefulShellRoute.indexedStack`; chọn tab chỉ đổi index của `IndexedStack`
  trong một frame, nên không có lớp opacity toàn màn hình nào phải dựng lại và
  branch cũ giữ nguyên vị trí cuộn, thiết bị đang chọn và luồng hội thoại. Một
  cross-fade giữa hai trang đầy đủ vừa làm màn hình tối đi ở giữa (hai lớp bán
  trong suốt) vừa tốn frame trên GPU yếu — đó là cảm giác "khựng" trước đây.
- Màn phụ chỉ fade + nhích lên 1,4 % trên một curve, và dùng
  `animation.drive(CurveTween(...))` thay cho `CurvedAnimation`: builder này
  chạy mỗi tick, còn `CurvedAnimation` tạo mới mỗi tick sẽ gắn listener trạng
  thái vào route animation mà không gỡ.
- Ba mức chuyển động, lưu trong preferences và áp dụng toàn app qua
  `SparkMotionScope`:
  - **Đầy đủ:** stagger, page fade, logo `start`/`loop`/`end` đầy đủ.
  - **Nhẹ:** bỏ stagger, `start`/`end` của logo rút còn 140 ms, loop dừng tĩnh.
  - **Tắt:** không tạo ticker, page chuyển tức thời, logo tĩnh. Cờ
    `MediaQuery.disableAnimations` của hệ thống cũng ép về mức này.

---

## 7. Bố cục responsive

| Chiều rộng | Điều hướng | Nội dung |
|---|---|---|
| `< 880` | Bottom `NavigationBar` 3 tab | Một cột; tab Thiết bị dùng dải thiết bị cuộn ngang (`ConversationPeerTile` compact) trên luồng hội thoại |
| `≥ 880` | `NavigationRail` 3 tab, logo ở đầu rail | Tab Thiết bị: sidebar hội thoại 304 px + luồng hội thoại; Trang chủ và Tệp dùng tối đa 1100 px |

- `PageScroll` sở hữu gutter, max width và scroll cho Trang chủ, Tệp
  và các màn phụ.
- `AppShell` dựng rail ở cửa sổ rộng, bottom bar ở cửa sổ hẹp, cộng một top bar
  gọn (logo, trạng thái node, tên máy). Không còn nút Cài đặt riêng vì Cài đặt
  là tab thứ ba.
- Màn phụ (`/trusted`, `/history`, `/transfers`) được bọc trong
  `SubPageScaffold`: `Scaffold` + thanh 56 px có nút quay lại, để chúng không
  trông như tab thứ tư và vẫn có `Material` cho ink khi rời khỏi shell.
- Tab Thiết bị dùng `IndexedStack`: segment **Thiết bị** giữ `ConversationsView`
  (dải thiết bị + luồng dưới 880, hai cột từ 880), segment **Tệp** giữ
  `MediaView`; chuyển segment không mất vị trí cuộn hay thiết bị đang chọn.
- Ba tab chính là ba branch của `StatefulShellRoute.indexedStack`; branch chỉ
  được dựng lần đầu khi mở tab, sau đó giữ nguyên state (cuộn, thiết bị, segment)
  khi rời đi và quay lại. `AppShell` nhận `StatefulNavigationShell` và gọi
  `goBranch`, không `context.go` — nhờ vậy chuyển tab không đẩy route và không
  phát lại animation vào màn.
- `ConversationsView` dùng `LayoutBuilder`: dưới `SparkBreakpoints.rail` (880) là
  dải thiết bị ngang + một luồng; từ 880 trở lên là hai cột. Composer giới hạn
  `SparkSizes.threadMax`; bong bóng giới hạn `SparkSizes.bubbleMax`; thẻ yêu cầu
  nhận giới hạn `SparkSizes.offerMax`.
- Thiết bị đang chọn nằm trong `selectedPeerProvider`, nên bấm một máy ở Trang
  chủ mở đúng hội thoại đó; segment nằm trong `devicesViewProvider`.
- Card tự responsive theo **bề rộng của card** qua
  `LayoutBuilder` + `sparkCardSize` (`SparkCardSize.compact < 360`,
  `regular < 520`, `wide ≥ 520`):
  - `DeviceCard`: compact bỏ pill trạng thái khỏi hàng tiêu đề và gom hành động
    xuống dưới; regular giữ một hành động; wide đủ nút đo/gửi.
  - `TransferCard`: ring/đường tiến độ nhỏ lại, hàng thông số và nút dừng/hủy
    rút gọn ở compact; danh sách tệp cuộn trong chiều cao giới hạn.
  - `IncomingOfferCard`, `ChatReceiptCard`: icon/tile và padding co theo bề
    rộng; hàng hành động xuống dòng thay vì tràn.
  - `ConversationPeerTile`: biến thể compact cho dải ngang và biến thể hàng
    cho sidebar.
  - `MediaView`: card tệp gọn lại ở màn hình hẹp, bỏ metadata phụ; hàng hành
    động xuống dòng. Mục không còn dùng được bị gạch ngang và vô hiệu hoá thẻ,
    không thêm badge hay dòng lý do.
- Các trang phụ vẫn giữ quy tắc cũ: hai cột Send từ 900 px, hàng cài đặt xuống
  dòng khi hẹp, gauge chẩn đoán co theo card, bảng interface ellipsis.
- Trạng thái rỗng: chưa có thiết bị thì tab Thiết bị hiện `EmptyState` với hành
  động ghép đôi; chưa có tệp nhận thì tab Tệp hiện `EmptyState` kèm
  nút mở thư mục nhận.

### 7.1. Đồng hồ và khung màn hình đặc biệt

- `SparkViewport` (trong `lib/core/layout/watch_layout.dart`) chọn
  `WatchShell` thay cho `AppShell` khi cạnh ngắn ≤ 300 px, hoặc cạnh ngắn ≤ 380
  px với tỉ lệ dài/ngắn ≥ 2.5 (khung rất hẹp hoặc rất thấp). Điện thoại
  (360×800, 20:9), máy tính bảng và desktop giữ nguyên shell tab/rail.
- `WatchShell` có ba trang vuốt ngang — **Hiện tại**, **Thiết bị**, **Cài đặt** —
  cùng dải icon gọn; khung rộng chuyển dải icon sang cạnh trái. Lựa chọn trang
  đồng bộ với branch của `StatefulShellRoute` nên deep link và thông báo mở
  đúng trang.
- Màn hình tròn đọc `isScreenRound` từ kênh Android `sparkdrop/platform` và thụt
  đều bốn cạnh để nội dung nằm trong hình vuông nội tiếp đường kính
  (`SparkWatch.roundInsetRatio` = 1 − 1/√2 ≈ 0.146). Màn hình vuông/chữ nhật
  không có inset này.
- Mỗi trang dùng `SingleChildScrollView` + `SparkWatch` (nút cao 42 px, ô icon
  28 px, trang tối đa 360 px) và giới hạn cỡ chữ 0.85–1.15 để không tràn trên
  khung 200×200. Thẻ lời mời nhận có nút Nhận/Từ chối inline; thẻ truyền có
  thanh tiến độ, tạm dừng/tiếp tục và hủy.
- Ghép đôi trên đồng hồ dùng `WatchPairSheet`: mã 6 số cỡ lớn, chọn thiết bị gần
  đây, bàn phím số riêng và xác nhận SAS bằng hai nút lớn Từ chối/Xác nhận —
  không cần bàn phím hệ thống hay hộp thoại QR quá khổ.
- Ghép gửi tệp trên đồng hồ mở picker gốc rồi gửi thẳng tới thiết bị đang chọn;
  màn hình chọn tệp của desktop không nằm trong luồng đồng hồ.

---

## 8. Thành phần

| Nhóm | Thành phần |
|---|---|
| Khung | `AppShell` (`NavigationRail`/`NavigationBar` 3 tab + top bar), `WatchShell` cho đồng hồ/khung đặc biệt (3 trang vuốt + dải icon), `SubPageScaffold` cho màn phụ (thanh quay lại), `PageScroll`, `PageHeader`, `SectionHeader` |
| Bề mặt | `SparkCard` (phẳng, viền 1 px, hover nhẹ) |
| Hành động | `FilledButton` (pill), `OutlinedButton`, `TextButton`, `IconButton` |
| Trạng thái | `StatusPill`, `PulseDot`, `EmptyState`, `SparkProgressRing`, `SpeedSparkline` |
| Dữ liệu | `DeviceCard`, `TransferCard`, `SparkAdaptiveGrid`, fingerprint mono, badge tin cậy |
| Hội thoại | `ConversationPeerTile`, `IncomingOfferCard` (Nhận/Từ chối inline), `ChatReceiptCard` |
| Tệp | `MediaView` (tab) + `mediaItemIcon` (icon theo loại tệp) |
| Thương hiệu | `SparkLogo`, `SparkWordmark` |
| Lớp phủ | `AlertDialog` giới hạn `SparkSizes.dialogMax`, `PairDeviceDialog`, `WatchPairSheet`, `PeerProbeSheet` |

Không còn `AuroraBackground`, `GradientButton`, `SparkGradients` hay `RadarView`.
`ReceiveOfferDialog` vẫn tồn tại nhưng `DesktopLifecycle` không tự mở nữa: yêu
cầu nhận đến hiển thị inline trong hội thoại của thiết bị gửi.

### 8.1. Trạng thái thiết bị

- `DeviceStatusPill` luôn gồm icon + chữ **Online** / **Offline**; màu chỉ là
  lớp nhấn thêm, không phải tín hiệu duy nhất.
- Thiết bị offline: avatar mờ, card viền nhạt, thêm dòng "Đã thấy … trước".
- Trang chủ và Thiết bị chia hai nhóm **Online** và **Thiết bị đã biết**.
  Nhóm rỗng vẫn có một dòng mô tả ngắn, không chiếm cả khối lớn.
- Gửi, đo đường truyền và ghép đôi nhanh bị vô hiệu khi thiết bị offline; tooltip
  và trạng thái disabled nêu lý do.

### 8.2. Chẩn đoán

- Thanh trên là chẩn đoán **toàn node**: tổng thông lượng đang chạy, đỉnh, tách
  gửi/nhận, danh sách thiết bị online.
- Thẻ **Kiểm tra mạng cục bộ** chạy với một thiết bị: Rust mở socket TCP trên
  địa chỉ loopback hoặc một đường mạng đang có (Wi-Fi, Ethernet, USB, hotspot)
  và chuyển 64 MiB trong RAM; kết quả nằm ở `snapshot.bench`. Không cần peer,
  không ghi tệp, không vào lịch sử.
- Đo từng thiết bị nằm trong `PeerProbeSheet` để không chặn màn hình: chọn
  8/32/128 MiB (mặc định 32), chạy qua TLS hiện có, không tạo offer/history.
  Trang chủ và trang Thiết bị đều mở được sheet này từ nút đo trên thẻ.
- Kết quả probe hiển thị tốc độ, thời gian và peer; lỗi giữ nguyên dữ liệu cũ.

### 8.3. Gửi nhiều đích

- Chọn tối đa 3 đích trên desktop, 2 trên Android; mỗi đích là một phiên Rust
  độc lập, có tiến trình, tạm dừng và hủy riêng.
- Ngân sách luồng chia theo số đích: 1 đích dùng toàn bộ, nhiều đích chia đều
  nhưng tối thiểu 1 và tối đa 8 luồng/đích.
- Nếu một đích lỗi, các phiên còn lại tiếp tục; notice tổng kết số phiên đã bắt
  đầu và số đích không khởi động được.

### 8.4. Thông báo trong app

- `SparkNotice` là component duy nhất cho success / warning / error; có icon,
  tiêu đề, nội dung, hành động tuỳ chọn và nút đóng.
- Lỗi không tự biến mất; thành công tự đóng sau vài giây.
- Thông báo ngoài app do `NotificationService` quyết định: bật/tắt tổng, lời mời
  nhận, hoàn tất/lỗi, chỉ khi chạy nền; chống trùng theo phiên và sự kiện.

### 8.5. Tệp đã nhận

- Bảng `transfers` (schema v4) có cột `items`: JSON các mục cấp cao nhất của
  phiên nhận — `name`, `path`, `size`, `modified_at`, `dir`, `external`. Chỉ lưu
  mục gốc, nên một thư mục 100 000 tệp vẫn là một dòng.
- Lệnh node `media_list` chỉ trả phiên **nhận đã hoàn tất**, mỗi mục kèm trạng
  thái hiện tại:
  - `ok` — còn tệp và kích thước/mtime khớp lúc nhận (thư mục chỉ cần còn tồn
    tại và vẫn là thư mục); mục `external` (SAF/MediaStore/đường dẫn tương đối)
    luôn `ok` vì Rust không stat được.
  - `missing` — không còn trên đĩa.
  - `modified` — kích thước hoặc mtime đã đổi, hoặc tệp thành thư mục.
  - `unknown` — bản ghi cũ trước schema v4, không có metadata để so; không bị
    coi là đã xoá.
- Trang chủ hiện 4 mục gần nhất; tab Tệp hiện đầy đủ, kèm đường dẫn
  đã lưu cho từng phiên. Giao diện không hiện badge hay lý do trạng thái: mục
  còn nguyên giữ nguyên, mục bị xoá/đổi bị gạch ngang text và vô hiệu hoá thẻ.
- Hành động: **Mở** tệp đầu tiên, **Mở thư mục** tại `save_path`, **Xoá** bản
  ghi khỏi danh sách qua `history_remove` (không xoá tệp). Xoá có xác nhận;
  mục không còn dùng được bị khoá các thao tác mở.
- Android: nội dung thật được công bố sang `Download/SparkDrop` hoặc SAF;
  `receive_relocate` cập nhật `save_path`/`items` sang đích hiển thị trước khi
  bản tạm trong vùng đệm riêng bị xoá, nên trạng thái và thao tác mở phản ánh
  tệp người dùng thấy.

---

## 9. Trạng thái màn hình

- **Loading:** spinner nhỏ trong vùng nội dung, không phủ toàn màn.
- **Rỗng:** icon + một câu giải thích + hành động chính.
- **Lỗi:** giữ dữ liệu cũ, banner đỏ có nút thử lại, không hiện mã lỗi trần.
- **Offline:** top bar hiện trạng thái quét; nội dung cục bộ vẫn dùng được.
- **Đang truyền:** tiến độ cập nhật tối đa 10 Hz; pause chuyển màu warning.
- **Hoàn tất:** check + nhãn xác minh; không confetti toàn màn.
- **Hội thoại tạm thời:** kết thúc phiên hủy giao dịch đang chạy, từ chối yêu
  cầu đang chờ và xóa lịch sử của thiết bị đó; hội thoại trở về trạng thái rỗng
  nếu không còn hoạt động.
- **Yêu cầu nhận:** thẻ inline chờ người dùng chọn Nhận/Từ chối; thiết bị tin
  cậy có auto-accept được nhận tự động và không hiện thẻ chờ.
- **Tệp đã nhận:** đường dẫn lưu hiển thị bình thường; không badge hay banner
  lý do. Tệp bị xoá/đổi bị gạch ngang text và vô hiệu hoá thẻ cùng nút mở.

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

- [x] Ba tab: Trang chủ, Thiết bị/Tệp, Cài đặt; rail ở cửa sổ rộng,
  bottom bar ở cửa sổ hẹp; Cài đặt không còn là nút riêng trên top bar.
- [x] Tab Tệp liệt kê tệp đã nhận kèm đường dẫn lưu; mục còn nguyên
  không có nhãn trạng thái, mục bị xoá/thay đổi bị gạch ngang và khoá thao tác
  do Rust kiểm tra trên đĩa.
- [x] Gửi file theo luồng nhắn tin; yêu cầu nhận hiển thị inline và chỉ nhận
  khi đồng ý hoặc thiết bị tin cậy bật auto-accept.
- [x] Kết thúc phiên hủy giao dịch, từ chối yêu cầu chờ và xóa lịch sử của
  thiết bị khỏi store (`history_clear`).
- [x] Mặc định nhận vào thư mục công khai `Downloads/SparkDrop` (desktop) /
  `Download/SparkDrop` (Android công bố từ vùng đệm riêng).
- [x] Card dùng `LayoutBuilder` + token `SparkBreakpoints`/`SparkSizes`/
  `SparkCardSize`; không hard-code màu/kích thước mới trong `features/`.
- [x] Không còn gradient trong mã UI.
- [x] Theme tối dùng primary trắng; theme sáng dùng cam tươi `#FF6A1A` với chữ
  nâu đen trên nền gần trắng.
- [x] Logo vector sắc nét ở 16–48 px, có animation và tôn trọng reduced motion.
- [x] Ba pha logo `start`/`loop`/`end` dùng chung widget; ảnh WebP trong README.
- [x] Trạng thái online/offline có pill + chữ + last seen, không chỉ dựa vào màu.
- [x] Chẩn đoán toàn node tách khỏi probe từng thiết bị.
- [x] Gửi đồng thời nhiều đích với giới hạn 3 desktop / 2 mobile.
- [x] Ba mức chuyển động lưu qua lần khởi động.
- [x] Notice trong app thống nhất; lỗi giữ tới khi đóng.
- [x] Không còn lưới/hero cố định chiều cao gây tràn.
- [x] `dart format`, `flutter analyze`, `flutter test` sạch.
- [x] `flutter build windows --debug` thành công.
- [ ] Build và kiểm thử lại APK Android trên máy thật sau thay đổi giao diện.
- [ ] Chụp ảnh store cho Windows/Android.
- [ ] Đo jank khi truyền dữ liệu thật bằng DevTools.
