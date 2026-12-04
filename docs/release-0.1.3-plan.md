# SparkDrop 0.1.3 — Kế hoạch cập nhật bổ sung

> Trạng thái: **kế hoạch, chưa triển khai**.
> Ngày lập: 2026-12-04.
> Căn cứ: phản hồi người dùng sau 0.1.2 và rà soát mã hiện tại.
> Liên quan: [`ui-ux-plan.md`](ui-ux-plan.md), [`brand.md`](brand.md),
> [`android.md`](android.md), [`windows.md`](windows.md), [`architecture.md`](architecture.md).

## 0. Tóm tắt điều hành

0.1.3 là bản **hoàn thiện trải nghiệm**, không đổi giao thức mạng. Protocol vẫn
là **v5**; không có thay đổi wire format, không buộc hai phía nâng cấp cùng lúc.

Phạm vi gồm 9 hạng mục:

1. Ảnh screenshot mới + mô tả UI/UX trên README.
2. Phân biệt rõ **thiết bị Online** và **Offline**.
3. Tách **chẩn đoán chung** (nút trên thanh trên) và **chẩn đoán từng thiết bị**
   (icon trên thẻ thiết bị).
4. Trả lời và triển khai **gửi đồng thời tới nhiều thiết bị** ở mức UI.
5. Làm mượt cuộn, thêm animation vào/ra và chuyển trang; có cài đặt **Tắt hiệu
   ứng** cho máy yếu.
6. Làm lại UI **thông báo trong app**.
7. Bổ sung **thông báo ngoài app** cho Windows và Android.
8. Tách thao tác dán đường dẫn thành hai nút **Text** và **Paste**.
9. Logo animation 3 pha **start / loop / end**, vẽ vector, dùng đúng chỗ trong app.

### Trả lời nhanh: hiện tại có truyền cùng lúc cho nhiều thiết bị được không?

**Về lõi: được, nhưng chưa được mở ra cho người dùng.**

- Mỗi lệnh `send` trong `sparkdrop-node` tạo một tác vụ độc lập
  (`self.runtime.spawn(...)` trong `core/crates/sparkdrop-node/src/lib.rs`), với
  `session_id`, kết nối điều khiển và bộ luồng riêng. Hai lệnh `send` tới hai
  thiết bị khác nhau chạy song song được; mỗi thiết bị nhận thấy một phiên riêng.
- Giới hạn hiện tại nằm ở UI: `SendScreen` chỉ giữ **một** `deviceId`; không có
  chọn nhiều đích, không có nhóm tiến trình, không có ngân sách luồng chung.
- Mỗi đích vẫn **đọc lại file nguồn** và gửi một bản riêng. Đây không phải
  broadcast 1→N chia sẻ chunk. Broadcast thật vẫn nằm ngoài phạm vi v1 (mục 10
  của `plan.md`).

**Quyết định cho 0.1.3:** mở gửi đồng thời tới **tối đa 3 thiết bị** trên desktop
và **2 thiết bị** trên mobile, với tổng số luồng bị chặn theo `max_threads`. Các
phiên vẫn độc lập; không thêm giao thức mới. Gửi 1→N chia sẻ chunk để sau.

---

## 1. Hiện trạng và khoảng trống

| Hạng mục | Hiện tại | Vấn đề | Đích 0.1.3 |
|---|---|---|---|
| Ảnh README | Chưa có mục screenshot; `docs/screenshots/` đang untracked, ảnh 0.1.2 | Người đọc không thấy sản phẩm; ảnh sẽ lệch sau khi đổi UI | Có bộ ảnh 0.1.3, có mô tả UI/UX và quy trình chụp lại |
| Online/Offline | Chỉ có chấm xanh nhỏ; offline gần như không khác biệt | Không nhận ra thiết bị đang tắt; dễ bấm gửi nhầm | Nhãn chữ + icon + kiểu thẻ + nhóm riêng + lý do không gửi được |
| Chẩn đoán | Một màn duy nhất; gauge lấy `probe` tới thiết bị tin cậy đầu tiên | Nút trên thanh trên lại đo tới một thiết bị; không xem được tốc độ mạng đang chạy | Tách "Chẩn đoán mạng" (chung) và "Đo đường truyền" (từng thiết bị) |
| Nhiều đích | UI một đích | Không dùng được khả năng chạy song song của lõi | Chọn nhiều đích, giới hạn và ngân sách luồng rõ ràng |
| Chuyển động | `reduceMotion` có tác dụng toàn cục nhưng **không được lưu**; nhiều animation vẫn chạy khi tắt | Máy yếu vẫn tốn CPU; thiếu cảm giác mượt | 3 mức chuyển động, lưu bền vững, tắt thật sự; cuộn và chuyển trang mượt |
| Thông báo trong app | `SnackBar` mặc định rải rác 7 chỗ | Thiếu nhận diện, khó đọc lỗi, không có hành động | `SparkNotice` có icon, màu, hành động, xếp hàng, animation |
| Thông báo ngoài app | Windows dùng balloon tray; Android dùng chung một channel `IMPORTANCE_LOW` | Đề nghị nhận im lặng, lẫn với tiến trình; không mở đúng chỗ | Channel riêng, ưu tiên đúng, bấm mở đúng màn, chỉ báo khi cần |
| Dán đường dẫn | Một nút "Dán đường dẫn" + icon paste trong ô nhập | Người dùng không rõ đang dán hay đang nhập | Hai hành động rõ: **Text** và **Paste** |
| Logo | `SparkLogo` chỉ có loop pulse + ring | Không có start/end; asset tham khảo là raster 256 px | 3 pha vector, dùng ở welcome/completion/about, xuất ảnh động nét |

### Trạng thái repo cần bảo toàn

- `app/lib/features/devices/widgets/pair_dialog.dart` đang có sửa đổi chưa
  commit (bọc `QrImageView` trong `SizedBox.square`). Giữ và commit trước khi
  bắt đầu 0.1.3 để không mất bản sửa.
- `app/tool/screenshots/capture_screenshots_test.dart` và `docs/screenshots/`
  đang untracked. 0.1.3 sẽ chính thức đưa công cụ và ảnh vào repo.
- `app/assets/logo/animation/logo_mark_loop.gif` chỉ là tư liệu cũ, không được
  khai báo trong `pubspec.yaml`; không dùng lại cho UI.

---

## 2. Quyết định thiết kế

### 2.1. Online / Offline

Không chỉ dùng màu. Mỗi trạng thái phải có **chữ + icon + kiểu bề mặt**:

| Trạng thái | Nhãn | Icon | Bề mặt | Hành động |
|---|---|---|---|---|
| Online | `Online` / `Đang online` | `wifi_tethering_rounded` hoặc chấm xanh | Bề mặt chuẩn, viền `border` | Gửi, đo đường truyền, ghép đôi |
| Offline | `Offline` / `Đang offline` | `cloud_off_rounded` | Avatar giảm độ tương phản, thẻ mờ nhẹ, viền nét đứt nếu hợp lý | Không gửi; xem chi tiết, ghép đôi lại |

- Thêm `lastSeen` (Unix giây) vào `PeerDevice`. Nguồn: `TrustedDevice.last_seen`
  đã có trong SQLite; chỉ cần đưa vào `PeerView` của node và model Dart.
- Offline chỉ áp dụng cho thiết bị đã từng thấy/đã tin cậy. Thiết bị lạ không
  xuất hiện trong danh sách "gần đây" khi không online.
- Trang chủ:
  - Mục **"Đang online"** hiển thị trước, kèm số lượng.
  - Mục **"Thiết bị đã biết"** (offline) ở dưới, thu gọn được; nếu không có
    thiết bị offline thì ẩn cả mục.
  - Bỏ cảm giác "4 thiết bị gần đây" khi thực tế chỉ 2 thiết bị online: subtitle
    đổi thành `2 đang online · 2 offline`.
- Danh sách đích gửi chỉ chứa thiết bị `online`. Nếu rỗng, hiện empty state
  "Không có thiết bị nào đang online" + nút làm mới.
- `DeviceCard`:
  - Dòng 1: tên + pill trạng thái.
  - Dòng 2: nền tảng · IP.
  - Dòng 3: tin cậy + "Offline 2 giờ trước" (nếu có).
  - Nút gửi bị disable khi offline, tooltip "Thiết bị đang offline".
  - Nút đo đường truyền chỉ hiện/hoạt động khi online.
- `DevicesScreen`: nhóm **Online** / **Offline** với tiêu đề và số lượng; hàng
  offline mờ hơn nhưng vẫn đọc được fingerprint và nút quên thiết bị.
- Không đổi protocol.

### 2.2. Tách chẩn đoán chung và chẩn đoán từng thiết bị

**Nút chẩn đoán trên thanh trên = chẩn đoán mạng chung.**

Màn `DiagnosticsScreen` mới:

1. **Thẻ "Tốc độ mạng hiện tại"**
   - Gauge/line chart lấy tổng `speedBps` của mọi phiên đang chạy, cập nhật theo
     nhịp poll 600 ms nhưng chart lấy mẫu 1 giây để không rung.
   - Hiển thị: tốc độ hiện tại, đỉnh trong phiên, tốc độ gửi/nhận tách riêng,
     số phiên đang chạy.
   - Khi không truyền: `0 MB/s` + "Đang chờ dữ liệu"; không bắt người dùng phải
     chọn thiết bị.
   - Nếu có `linkSpeedMbps` từ hệ điều hành: hiển thị "Link 1 Gbps · Ethernet"
     hoặc "Wi-Fi 866 Mbps" cạnh gauge.
2. **Thông tin mạng**
   - Interface, địa chỉ LAN, cổng TCP, TLS, trạng thái node, số thiết bị
     online/offline, cảnh báo.
3. **Danh sách thiết bị online**
   - Mỗi hàng có nút "Đo" mở sheet đo tới thiết bị đó. Đây là lối tắt; hành vi
     giống icon trên thẻ thiết bị.
4. **Nhật ký + xuất log** giữ nguyên.

**Icon trên từng thiết bị = đo đường truyền từ máy này sang máy kia.**

- Icon `speed_rounded` (hoặc `network_check_rounded`) trên `DeviceCard` và hàng
  thiết bị trong `DevicesScreen`.
- Mở `PeerProbeSheet`:
  - Tên thiết bị, fingerprint rút gọn, trạng thái online.
  - Nút "Bắt đầu đo" (mặc định 32 MiB, có thể chọn 8/32/128 MiB trong mục nâng
    cao; giới hạn bởi `MAX_PROBE_BYTES` 256 MiB).
  - Tiến trình và kết quả: MB/s, thời gian, so sánh với lần trước/link rate.
  - Lỗi thân thiện: timeout, fingerprint mismatch, thiết bị offline.
- Chỉ chạy **một phép đo tại một thời điểm** để số đo không bị nhiễu. Thiết bị
  khác hiện trạng thái "Đang đo thiết bị khác".
- Kết quả lưu trong bộ nhớ phiên theo `peer_id` (map ở `NodeController`), vì
  `snapshot.probe` của Rust chỉ giữ lần gần nhất. Không cần đổi API Rust; nếu
  sau này cần lịch sử đo, thêm bảng SQLite ở bản sau.
- `net_test` hiện có đã dùng mutual TLS + `PROBE`/`PROBE_ACK`, không hiện offer,
  không ghi history. Giữ nguyên.

**Link speed (P1):**

- Thêm method `networkLink` vào `sparkdrop/platform` (Android) và
  `sparkdrop/desktop` (Windows):
  - Android: `ConnectivityManager` + `WifiManager.linkSpeed`, loại transport,
    tên mạng; trả `null` nếu không đọc được.
  - Windows: `GetAdaptersAddresses` để lấy `TransmitLinkSpeed`/`ReceiveLinkSpeed`
    của adapter đang hoạt động; fallback `null`.
- Không dùng số này để tính KPI; chỉ là thông tin tham khảo.
- Nếu không làm kịp, ẩn dòng link rate; không chặn phần còn lại.

### 2.3. Gửi đồng thời nhiều thiết bị

**Phạm vi 0.1.3:** nhiều phiên độc lập, không phải broadcast 1→N.

- `SendScreen` đổi từ một `deviceId` sang `Set<String> targetIds`.
  - Mở từ trang chủ với một thiết bị: tập có 1 phần tử.
  - Nút "Thêm thiết bị" mở dialog checkbox chỉ các thiết bị online.
  - Desktop tối đa 3 đích; mobile tối đa 2 đích. Vượt giới hạn: disable checkbox
    và hiện gợi ý.
  - Hiển thị tổng: "Gửi tới 2 thiết bị · 1,2 GB · 480 tệp".
- Khi bắt đầu:
  - Gọi `NodeService.send` cho từng đích bằng `Future.wait`, mỗi lệnh tạo một
    phiên Rust độc lập.
  - Chia ngân sách luồng: `streams = clamp(max_threads ~/ n, 2, 8)`; tổng không
    vượt `max_threads`. Với `n = 1`, giữ nguyên hành vi cũ.
  - Nếu một đích lỗi ngay, các đích khác vẫn tiếp tục; toast tổng hợp
    "Đã bắt đầu 2/3 phiên" và lỗi chi tiết trong Transfers/History.
- Transfers:
  - Mỗi đích là một thẻ riêng (đã hoạt động như vậy).
  - Thêm nhãn nhóm nhẹ "Gửi cùng lúc" dựa trên cùng `source_paths` + thời điểm
    bắt đầu, nếu không phức tạp thì bỏ qua.
- Giới hạn và tài liệu:
  - Ghi rõ mỗi đích nhận một bản sao, tốn gấp N lần băng thông đọc/ghi nguồn.
  - Khuyến nghị dùng 1 đích khi gửi file rất lớn hoặc mạng Wi-Fi yếu.
  - Broadcast 1→N chia sẻ chunk: ngoài phạm vi 0.1.3.
- Không đổi `send` command của Rust. Chỉ thêm test UI và test tính toán luồng.

### 2.4. Chuyển động và cuộn

Mục tiêu: mượt hơn, có cảm giác "vào/ra" rõ, nhưng **tắt được hoàn toàn**.

- Thay `reduceMotion` boolean bằng `MotionPreference`:
  - `full` — mặc định.
  - `reduced` — fade ngắn, không loop/stagger.
  - `off` — không animation trang trí; chuyển trang tức thời; logo tĩnh.
- Lưu vào `preferences.json` trên desktop và `SharedPreferences` trên Android
  (hiện `AppSettings` chỉ nằm trong bộ nhớ, nên tắt xong mở lại là mất).
- `app.dart` map sang `MediaQuery.disableAnimations`; thêm `SparkMotionScope`
  để widget tự hỏi "có được animate không" và lấy duration đã scale.
- Chuyển trang:
  - Giữ `CustomTransitionPage` fade + slide 2% cho route con.
  - `AppShell` thêm fade/translate nhẹ khi đổi tab, **không tạo lại**
    `navigationShell` để giữ state từng tab.
  - Dialog/sheet dùng scale 0.98→1 + fade; toast trượt lên/xuống.
- Cuộn:
  - `PageScroll` giữ API hiện tại, bổ sung biến thể sliver cho danh sách dài.
  - Transfers/History/Devices chuyển các `for` trong `Column` sang
    `SliverList.builder` (hoặc `ListView.builder` có header) để không build toàn
    bộ lịch sử mỗi lần poll.
  - Thêm `Scrollbar` hiển thị trên desktop, `PageStorageKey` cho từng tab,
    `ScrollConfiguration` để wheel/trackpad mượt và không kéo chọn chữ ngoài ý.
  - `RepaintBoundary` cho logo, gauge, sparkline; tránh `Opacity` trên cây lớn.
  - Chỉ animate `transform` và `opacity`; stagger tối đa 6 item, 30–40 ms/item.
- Khi `off`:
  - Bỏ loop logo, ring, pulse, stagger, page transition, hover lift.
  - Vẫn giữ thay đổi màu/viền tức thời để không mất phản hồi.
- Kiểm thử hiệu năng trên Windows release + DevTools; mục tiêu không có frame
  > 16 ms khi cuộn danh sách mẫu và khi đang truyền.

### 2.5. Thông báo trong app

Thay toàn bộ `SnackBar` mặc định bằng một thành phần thống nhất:

- `SparkNotice` gồm: icon trong ô màu, tiêu đề ngắn, nội dung, hành động phụ,
  nút đóng, thanh thời gian tự đóng.
- Biến thể: `info`, `success`, `warning`, `error`, `offer`.
- Vị trí: nổi phía dưới, canh giữa; desktop rộng tối đa 520 px, mobile full
  chiều rộng trừ gutter, nằm trên bottom navigation.
- Xếp hàng tối đa 3; lỗi không tự đóng; hover/focus tạm dừng đếm giờ.
- Animation vào: fade + trượt 8 px; ra: fade + trượt 8 px; tắt khi `off`.
- Lỗi kỹ thuật: hiển thị câu thân thiện, chi tiết trong expandable/copy; không
  đổ raw `$error` lên mặt người dùng nếu là lỗi mạng phổ biến.
- `Semantics(liveRegion: true)`; nút có nhãn; hit target ≥ 44 px trên mobile.
- Offer banner trên trang chủ dùng cùng ngôn ngữ thị giác: avatar thiết bị, tên
  file, số mục/dung lượng, hai nút Chấp nhận/Từ chối; thêm nhãn "Thiết bị lạ"
  nếu chưa tin cậy.
- Thay 7 chỗ đang gọi `ScaffoldMessenger.showSnackBar` (home, send, settings,
  diagnostics, history, welcome, receive offer dialog).

### 2.6. Thông báo ngoài app (Windows, Android)

Kiến trúc chung trong Dart:

- `NotificationService` quyết định có báo hay không dựa trên:
  - cài đặt bật/tắt;
  - `AppLifecycleState` (chỉ báo ngoài app khi app ở background/mất focus, trừ
    khi người dùng chọn "luôn báo");
  - chống trùng theo `session_id + event`.
- In-app toast vẫn hiện khi app đang mở; thông báo ngoài app không thay thế toast.

**Android**

- Tách 3 channel:
  - `sparkdrop_offers` — `IMPORTANCE_HIGH`, có âm thanh/rung, cho đề nghị nhận.
  - `sparkdrop_results` — `IMPORTANCE_DEFAULT`, cho hoàn tất/lỗi.
  - `sparkdrop_transfers` — `IMPORTANCE_LOW`, notification tiến trình của
    `TransferService` (giữ như hiện tại).
- Sửa `TransferService.notify` để nhận `type`, tạo notification id riêng, group
  theo loại.
- Bấm thông báo mở đúng màn:
  - Offer → mở app, đưa người dùng tới banner/offer đang chờ.
  - Hoàn tất → mở Transfers/History.
  - Lỗi → mở Transfers với phiên lỗi.
  - Dùng `PendingIntent` + extra `route`/`session`; `MainActivity` đọc intent và
    chuyển cho Flutter qua method channel.
- Quyền:
  - Xin `POST_NOTIFICATIONS` đúng lúc (lần đầu có offer hoặc trong Settings).
  - Nếu bị từ chối, hiện banner trong app + nút mở cài đặt hệ thống.
  - Ghi rõ trong Settings trạng thái quyền.
- Hành động Accept/Decline trên notification (P1):
  - Chỉ khả thi khi tiến trình app còn sống; nếu app bị kill, bấm chỉ mở app.
  - Dùng `BroadcastReceiver` → method channel → `respondOffer`.
  - Nếu không kịp, ship bản bấm-mở-app trước; không hứa hẹn hành động native.
- Foreground notification: thêm nút Hủy phiên (P1), cập nhật tối đa 2 giây/lần
  như hiện tại.

**Windows**

- Hiện tại `ShowNotification` dùng balloon `NIIF_INFO` của tray; chỉ hoạt động
  khi tray đã tạo, không có hành động, dễ bị bỏ qua.
- 0.1.3:
  - Spike toast WinRT (`Windows.UI.Notifications`) với AUMID
    `app.sparkdrop.sparkdrop`; tạo shortcut Start Menu có AUMID nếu cần.
  - Nếu toast không khả dụng trong môi trường chưa đóng gói, fallback balloon
    hiện tại nhưng đổi icon/âm thanh phù hợp và bấm vào mở cửa sổ.
  - Chỉ báo khi cửa sổ ẩn/minimize hoặc không focus (theo dõi `WM_ACTIVATE`).
  - Bấm toast: hiện cửa sổ và điều hướng tới Transfers/Offer.
  - Không cố vượt Focus Assist; tôn trọng cài đặt hệ thống.
- Settings:
  - "Thông báo ngoài app" (master).
  - "Đề nghị nhận", "Hoàn tất và lỗi" (sub).
  - "Chỉ khi app ở nền" (mặc định bật).
- Ghi chú giới hạn trong `docs/windows.md`: bản unsigned/single-file có thể cần
  shortcut Start Menu để toast hoạt động; nếu không, balloon là fallback.

### 2.7. Text và Paste

Tách hành động dán đường dẫn thành hai nút độc lập, nhãn **Text** và **Paste**:

- **Text**: mở dialog nhập nhiều dòng, trống hoặc giữ nội dung đang có; người
  dùng gõ/sửa rồi bấm Thêm. Không đọc clipboard.
- **Paste**: đọc clipboard ngay; nếu parse được đường dẫn thì thêm thẳng vào
  danh sách; nếu rỗng/không hợp lệ thì mở dialog Text với thông báo ngắn.
- Ở `PathInputField` (Send): bỏ icon paste trong ô nhập; đặt hai nút Text/Paste
  cạnh nút Thêm, hoặc cùng hàng `Wrap` để không tràn khi hẹp.
- Ở drop zone trang chủ: bốn hành động Chọn tệp / Chọn thư mục / Text / Paste;
  `Wrap` để xuống dòng đẹp ở mobile.
- Giữ parser hiện tại (`parsePastedPaths`) để hỗ trợ nhiều dòng, dấu ngoặc kép
  kiểu Explorer, khoảng trắng.
- Xử lý lỗi clipboard (Android 13+ có thể hỏi quyền/khoảng trắng) bằng notice
  thân thiện, không crash.
- Nhãn hiển thị đúng "Text" và "Paste" theo yêu cầu; phần mô tả phụ có thể bản
  địa hóa ("Nhập đường dẫn" / "Dán từ clipboard").

### 2.8. Logo animation 3 pha

Không dùng lại APNG/GIF/WebP 256 px trong
`D:\download\SparkDrop\app_logo_assets\animation`; bản đó là raster, không hợp
với mark vector và sẽ mờ ở màn hình HiDPI. Chỉ tham khảo **nhịp điệu**: quả cầu
hiện ra, các dải quét, ngôi sao bật lên, rồi thu lại.

Thiết kế lại bằng `CustomPainter`:

| Pha | Thời lượng | Chuyển động | Kết thúc |
|---|---|---|---|
| `start` | 1000–1200 ms | Cầu fade + scale 0.92→1; 3 dải hiện lần lượt bằng `PathMetric` (stagger 80 ms); sao bật scale 0→1 với easeOutBack nhẹ; ring lan 1 lần | Đúng trạng thái `loop` tại t=0 |
| `loop` | 2400 ms | Sao nhấp nhô 1.00→1.035→1.00; một vệt sáng chạy dọc dải (opacity 0.10); ring lan rồi tắt; lặp liền mạch | Quay về khung đầu, không giật |
| `end` | 700–900 ms | Sao thu nhỏ, dải rút về tâm, cầu fade + scale 1→0.94; ring tắt | Mark tĩnh hoặc biến mất |

Quy tắc:

- Không xoay, không lật, không méo hình học mark.
- Chỉ `transform`/`opacity`/`PathMetric`; `RepaintBoundary`; không `saveLayer`
  toàn màn mỗi frame nếu có thể.
- Tôn trọng `reduced`/`off`: hiển thị mark tĩnh, start/end chỉ còn fade 120 ms,
  loop tắt.
- `SparkLogo` nhận `phase` (`start`, `loop`, `end`, `idle`) và `onCompleted`.
- `SparkLogoAnimator` điều phối start → loop; khi unmount/route rời đi thì end
  nếu cần; dùng `TickerMode` để dừng khi tab bị ẩn.

Điểm dùng trong app:

| Vị trí | Pha | Ghi chú |
|---|---|---|
| Welcome/onboarding | start → loop | Logo lớn; loop dừng khi bấm Bắt đầu |
| Shell rail/top bar | idle | Tĩnh để tiết kiệm CPU |
| Splash/first frame | start | Fade + scale 560 ms như hiện tại, nối vào welcome |
| Hoàn tất truyền | end | Dùng trong thẻ hoàn tất hoặc notice, kích thước nhỏ |
| Settings > About | loop | Có nút "Phát lại" để xem start/loop/end |
| README/brand | loop (WebP) | Ảnh động xuất từ vector, không bundle vào app |

Xuất ảnh động:

- Thêm tool `app/tool/logo/export_logo_test.dart` render frame
  trong suốt ở 1024 px (hoặc 512 px cho README).
- Ghép thành WebP/APNG bằng ImageMagick/ffmpeg; lưu
  `docs/brand/logo-start.webp`, `logo-loop.webp`, `logo-end.webp`.
- Không commit spritesheet/frame thô; chỉ commit ảnh động đã nén và tool tạo.
- README dùng `logo-loop.webp`; `docs/brand.md` mô tả 3 pha + thời lượng.

---

## 3. Workstreams

Thứ tự ưu tiên: A → B → C → D → E → F → G → H → I → J → K.
Có thể chạy song song B với C/D, và I với G/H.

### A. Phiên bản và hạ tầng release

- `app/pubspec.yaml`: `version: 0.1.3+6`.
- `app/lib/core/app_info.dart`: `appVersion = '0.1.3'`, giữ `appStage = 'Stable'`
  (hoặc `Beta` nếu chưa kiểm thử Android thật).
- `README.md`: bảng Download đổi 0.1.2 → 0.1.3.
- `CHANGELOG.md`: mục `[0.1.3] - 2026-12-XX` với Added/Changed/Fixed đầy đủ.
- Kiểm tra `scripts/package-windows.ps1` lấy version từ pubspec; nếu hard-code
  thì sửa.
- Không commit `dist/`, `app/build/`, `core/target/`, `jniLibs/`.

**Nghiệm thu:** `flutter build windows --debug` và `flutter build apk --debug`
đều báo 0.1.3; About/Diagnostics hiển thị 0.1.3.

### B. Screenshot + README UI/UX

- Mở rộng `app/tool/screenshots/capture_screenshots_test.dart`:
  - Thêm snapshot online/offline rõ ràng (2 online, 2 offline).
  - Thêm màn Diagnostics mới (gauge có số, link rate, danh sách online).
  - Thêm `PeerProbeSheet` đang chạy và có kết quả.
  - Thêm Send nhiều đích.
  - Thêm notice in-app (success/error/offer).
  - Thêm 3 khung logo start/loop/end (nếu tool logo tách riêng thì link).
  - Chụp desktop 1280×800 @2x và mobile 390×844 @2x; light + dark cho home.
  - Ảnh phải hiển thị đúng `v0.1.3`.
- Đặt tên file ổn định trong `docs/screenshots/` (xem mục 5).
- Tối ưu PNG (oxipng/pngquant nếu có) nhưng không làm mờ chữ.
- README:
  - Mục **Screenshots** sau Features, dùng bảng 2 cột hoặc gallery.
  - Mỗi ảnh có alt text và caption ngắn.
  - Mục **UI/UX** mô tả: định hướng phẳng, điều hướng rail/bottom bar, phân biệt
    online/offline, chẩn đoán, chuyển động + tắt hiệu ứng, thông báo, logo 3 pha,
    khả năng tiếp cận, i18n.
  - Liên kết `docs/ui-ux-plan.md` và `docs/brand.md`.
- Cập nhật `docs/ui-ux-plan.md` lên v2.1: motion levels, trạng thái thiết bị,
  diagnostics split, notice, logo phases.
- Cập nhật `docs/brand.md`: mục animation 3 pha + ảnh WebP.
- Ghi chú trong `app/tool/screenshots/README` (nếu cần) cách chạy lại.

**Nghiệm thu:** README render đúng trên GitHub; ảnh không vỡ; không có ảnh 0.1.2
lẫn 0.1.3; tool chạy lại được bằng một lệnh.

### C. Online / Offline

Thay đổi:

- Rust:
  - `PeerView` thêm `last_seen: Option<i64>`.
  - `refresh_from_discovery` lấy `record.last_seen` cho offline; online có thể
    dùng `now` hoặc `record.last_seen`.
  - Giữ sort online trước, trusted trước, tên A→Z.
- Dart:
  - `PeerDevice` thêm `lastSeen`; parse JSON.
  - `formatRelativeTime` trong `core/utils/formatters.dart` (mới hoặc mở rộng).
- UI:
  - `DeviceCard`: pill Online/Offline, last seen, disable gửi/đo.
  - `HomeScreen`: hai section Online/Offline; subtitle đếm đúng.
  - `DevicesScreen`: nhóm Online/Offline; hàng offline mờ; menu quên vẫn dùng.
  - `_SelectPeerDialog` và `_pickDevice` chỉ online; empty state rõ.
- L10n: `online`, `offline`, `lastSeenAgo`, `offlineSendHint`,
  `onlineNowCount`, `knownDevices`, `deviceOffline`.
- Test:
  - Widget test: offline card có nhãn chữ, nút gửi disabled.
  - Rust test: `PeerView` serialize có `last_seen`; sort đúng.

**Nghiệm thu:** Trong ảnh chụp, iPad offline có nhãn "Offline" rõ ràng; bấm gửi
không mở Send; danh sách đích không chứa offline.

### D. Chẩn đoán

- `DiagnosticsScreen`:
  - Bỏ `_runTest` peer-based khỏi màn chung.
  - Gauge lấy tổng `snapshot.transfers.where(active).fold(speedBps)`.
  - Thêm sparkline 60 điểm (1 điểm/giây) trong `NodeController` hoặc widget
    `StatefulWidget` local; tránh rebuild toàn màn.
  - Thêm thẻ link rate từ `PlatformIntegration.networkLink()` (P1).
  - Thêm danh sách online + nút Đo mở `PeerProbeSheet`.
- `PeerProbeSheet` (mới):
  - Dùng `ref.watch(nodeProvider).snapshot.probe`; nếu `probe.peerId` khớp và
    `running` → progress; nếu `failed` → lỗi; nếu `done` → kết quả.
  - Nút chọn kích thước (8/32/128 MiB) chỉ khi chưa chạy; mặc định 32 MiB.
  - Lưu kết quả vào `NodeController` map `Map<String, ProbeInfo>`; xóa khi
    thiết bị offline quá lâu hoặc khi reset.
- `DeviceCard`/`DevicesScreen`: icon speed mở sheet; disable offline.
- L10n: `networkDiagnostics`, `currentSpeed`, `peakSpeed`, `linkRate`,
  `measureLink`, `probeRunning`, `probeResult`, `probeFailed`, `probeSize`,
  `probeBusyOther`.
- Test:
  - Widget: diagnostics hiển thị tổng tốc độ từ 2 transfer.
  - Widget: probe running/done/failed cho đúng peer.
  - Rust: không đổi; chạy lại test probe hiện có.

**Nghiệm thu:** Nút trên thanh trên mở màn chung, không cần chọn thiết bị; icon
trên thiết bị mở sheet đo đúng thiết bị; kết quả hiển thị MB/s và thời gian.

### E. Gửi nhiều đích

- `SendScreen`:
  - `Set<String> _targetIds`; khởi tạo từ `deviceId`.
  - `_pickTargets()` dialog checkbox online, giới hạn 3/2.
  - Summary hiển thị danh sách đích dạng chip; bỏ chip để loại.
  - `_start`: `Future.wait` cho từng đích; streams chia theo số đích.
- `NodeController.sendMany(...)` (mới) hoặc giữ `send` và gọi nhiều lần; thêm
  helper để test.
- `TransfersScreen`: nhãn nhóm nhẹ (tùy chọn) và tổng throughput đã có.
- L10n: `sendToDevices`, `addRecipient`, `recipientLimit`, `sendingToCount`,
  `startedSessions`.
- Test:
  - Widget: chọn 2 đích gọi `send` 2 lần; chọn quá giới hạn bị chặn.
  - Unit: công thức streams `n=1..4` không vượt `max_threads`.
  - Manual: 2 máy nhận cùng lúc; hủy một phiên không ảnh hưởng phiên kia.

**Nghiệm thu:** Gửi 2 thiết bị cùng lúc thấy 2 thẻ tiến trình; mỗi bên nhận được
file; không có lỗi port/session.

### F. Chuyển động, cuộn, hiệu năng

- `AppSettings`: `MotionPreference motion` thay `bool reduceMotion`; giữ getter
  `reduceMotion` tạm thời để không vỡ code cũ.
- `AppPreferences`: thêm `motion`, lưu/đọc JSON + Android SharedPreferences;
  migrate giá trị cũ nếu có.
- `SettingsNotifier`: load từ preferences; setter lưu ngay.
- `app.dart`: `disableAnimations = system || motion != full`.
- `SparkMotionScope` + helper `SparkMotion.of(context)`:
  - `enabled`, `duration(token)` trả 0 khi off, scale 0.5 khi reduced.
- `app_router`: dùng helper cho `transitionDuration`; `off` dùng
  `NoTransitionPage` hoặc duration zero.
- `AppShell`: fade/translate khi đổi tab, không recreate `navigationShell`.
- `PageScroll`:
  - Thêm `PageSliverScroll` (mới) cho màn dài.
  - Transfers/History/Devices dùng sliver builder; giữ header và empty state.
  - `Scrollbar` + `PageStorageKey` + physics phù hợp desktop/mobile.
- Audit `flutter_animate` trong home/devices/send/transfers/history: bọc bằng
  `if (motion.enabled)` hoặc dùng `Animate` với duration zero.
- `SettingsScreen`: thêm selector 3 mức **Đầy đủ / Nhẹ / Tắt**; mô tả máy yếu.
- Test:
  - Widget: chọn Tắt → `MediaQuery.disableAnimations` true; mở lại app vẫn Tắt.
  - Widget: đổi tab không mất state (scroll/test field).
  - Manual: DevTools frame chart khi cuộn History 500 mục; khi truyền.

**Nghiệm thu:** Cuộn không giật; chuyển tab có fade nhẹ; tắt hiệu ứng thì không
còn loop/transition; cài đặt được lưu qua lần chạy sau.

### G. Thông báo trong app

- Tạo `app/lib/core/widgets/spark_notice.dart`:
  - `SparkNotice` widget + `showSparkNotice(context, ...)`.
  - Dùng `ScaffoldMessenger` với `SnackBar` tùy biến (shape, border, background,
    padding, width 520/420) để không cần overlay phức tạp.
  - Queue, auto-dismiss, action, close; `Semantics(liveRegion: true)`.
- Thay 7 chỗ `SnackBar` hiện có.
- Nâng cấp `_OfferBanner` trong `HomeScreen`: layout, avatar, nhãn tin cậy, nút.
- Test widget cho 4 biến thể + action + auto-dismiss; đảm bảo không còn
  `SnackBar` mặc định trong `lib/features`.

**Nghiệm thu:** Thông báo có nhận diện SparkDrop, đọc rõ trên light/dark, không
che bottom navigation, lỗi không tự biến mất.

### H. Thông báo ngoài app

- Dart:
  - `core/notifications/notification_service.dart` với `NotificationEvent`
    (`offer`, `completed`, `failed`, `pairing`), `NotificationSettings`.
  - `NodeController._maybeNotify` gọi service; bỏ gọi trực tiếp
    `DesktopIntegration.notify`.
  - Theo dõi lifecycle bằng `WidgetsBindingObserver` hoặc `DesktopLifecycle`.
- Android:
  - `TransferService.kt`: 3 channel, `notify` nhận type, content intent extras.
  - `MainActivity.kt`: đọc intent khởi động, chuyển route cho Flutter; method
    channel `initialRoute`/`notificationRoute`.
  - `AndroidManifest.xml`: receiver cho action (P1), quyền đã có.
- Windows:
  - `flutter_window.cpp/.h`: spike toast; `SetCurrentProcessExplicitAppUserModelID`;
    tạo shortcut AUMID nếu cần; fallback balloon.
  - `WM_ACTIVATE` để biết focus.
- Settings: master + sub toggle; lưu bền vững.
- Docs: `docs/android.md` (channel/quyền), `docs/windows.md` (toast/AUMID).
- Test:
  - Unit: service không báo khi tắt, không trùng session.
  - Manual Android: app nền, offer → notification có âm thanh; bấm mở đúng.
  - Manual Windows: minimize, offer/xong → toast/balloon; bấm mở cửa sổ.

**Nghiệm thu:** Thông báo đề nghị nhận không còn im lặng; hoàn tất/lỗi mở đúng
màn; không spam khi app đang mở.

### I. Text / Paste

- `PathInputField`: bỏ suffix paste; thêm `Text` (focus/submit dialog) và
  `Paste` (clipboard) + `Thêm`.
- `PathPasteDialog`: đổi thành dialog Text thuần; thêm hàm `pastePaths()`.
- `DropZone`: thêm `Text` và `Paste`; `Wrap` responsive.
- `HomeScreen`: `_pasteAndSend` gọi Paste trực tiếp; `Text` mở dialog.
- L10n: `textPath`, `pastePath`, `pasteEmpty`, `pasteFailed`.
- Test: clipboard mock; parse nhiều dòng/ngoặc kép; Text không đọc clipboard;
  Paste không mở bàn phím.

**Nghiệm thu:** Hai nút riêng biệt, nhãn đúng "Text"/"Paste"; mobile không tràn.

### J. Logo 3 pha

- `spark_logo.dart`:
  - `enum SparkLogoPhase { start, loop, end, idle }`.
  - `SparkLogo(phase: ...)`, `onCompleted`.
  - Painter nhận `phase` + `progress`; precompute path metrics.
  - `SparkLogoAnimator` hoặc logic trong state: start → loop; end khi được yêu cầu.
- `welcome_screen.dart`: start → loop; end trước khi vào app.
- `settings_screen.dart` About: loop + nút phát lại.
- `transfer_card.dart`/completion notice: end nhỏ.
- `tokens.dart`: thêm duration `logoStart`, `logoLoop`, `logoEnd`.
- Tool xuất ảnh động + README/brand.
- Test:
  - Golden/pump tại t=0, giữa, cuối cho 3 pha.
  - `off` → không tick; mark tĩnh.
  - `start` kết thúc ở trạng thái loop t=0 (không nhảy).

**Nghiệm thu:** 3 pha rõ ràng, không răng cưa ở 16–1024 px; welcome dùng start;
kết thúc truyền dùng end; README có WebP loop.

### K. Tài liệu và kiểm thử tổng

- `docs/ui-ux-plan.md` v2.1.
- `docs/brand.md` animation.
- `docs/android.md`, `docs/windows.md` notification.
- `docs/architecture.md` multi-send, notification service.
- `README.md` screenshots + UI/UX.
- `CHANGELOG.md`.
- Chạy toàn bộ lệnh ở mục 8.

---

## 4. Đặc tả UI chi tiết

### 4.1. Device card

```
┌──────────────────────────────────────────────┐
│ [avatar]  Tên thiết bị            [Online]   │
│           Windows · 192.168.1.24:47200       │
│           [Tin cậy]  ·  Đã thấy 2 phút trước │
│                                  [Đo] [Gửi]  │
└──────────────────────────────────────────────┘
```

- Online: pill xanh, avatar bình thường, nút Đo/Gửi bật.
- Offline: pill xám + `cloud_off`, avatar giảm opacity 0.55, nền `surfaceSunken`,
  nút Đo/Gửi disable, dòng "Offline · 2 giờ trước".
- Không dùng màu làm tín hiệu duy nhất; pill luôn có chữ.

### 4.2. Diagnostics (chung)

```
Chẩn đoán mạng
Tốc độ đang truyền trên thiết bị này

┌──────────────────────────────┐  ┌────────────────────┐
│  [gauge / sparkline]         │  │ Link: Wi-Fi 866    │
│  84.2 MB/s                   │  │ Gửi: 60 / Nhận: 24 │
│  Đỉnh: 112 MB/s · 2 phiên    │  │ Online: 2 · Off: 2 │
└──────────────────────────────┘  └────────────────────┘
[Thiết bị online: Đo tới Laptop-01] [Đo tới Pixel 9]
Giao diện mạng · Nhật ký · Xuất log
```

- Gauge scale động: `max(100 MB/s, đỉnh * 1.2)`; không cố định 1200 MB/s gây
  cảm giác luôn thấp.
- Không có nút "Chạy đo" bắt buộc chọn peer ở màn chung.

### 4.3. Peer probe sheet

```
Đo đường truyền
Laptop-01 · Windows · 192.168.1.24
Fingerprint 3d5e…0718

[progress bar]
Đang gửi 32 MiB qua TLS 1.3…
hoặc
84.2 MB/s · 380 ms · 32 MiB
So với link 1 Gbps: 67%

[Đo lại] [Đóng]
```

- Trạng thái: idle → running → done/failed.
- Chỉ một probe; nếu phiên khác đang chạy, disable nút và giải thích.
- Lỗi mapping: timeout, mất kết nối, fingerprint, offline.

### 4.4. Notice

```
┌──────────────────────────────────────────────┐
│ [✓]  Đã gửi xong                  [Xem] [×]  │
│      Laptop-01 · 1.2 GB · 18 giây            │
│      ▓▓▓▓▓▓▓▓▓▓▓▓░░░░░░ (tự đóng)            │
└──────────────────────────────────────────────┘
```

- Icon vuông 28–32 px, nền màu nhạt; tiêu đề 600; body 13–15 px.
- Error: viền danger, không auto-dismiss, có nút "Sao chép chi tiết" nếu là lỗi.
- Action tối đa 1; nút đóng luôn có.

### 4.5. Motion tokens

| Token | Full | Reduced | Off |
|---|---|---|---|
| `instant` | 80 ms | 0 | 0 |
| `fast` | 140 ms | 80 ms | 0 |
| `base` | 200 ms | 100 ms | 0 |
| `slow` | 280 ms | 120 ms | 0 |
| `page` | 320 ms | 120 ms | 0 |
| `hero` | 560 ms | 160 ms | 0 |
| `celebrate` | 800 ms | 200 ms | 0 |
| `logoStart` | 1100 ms | 160 ms | 0 |
| `logoLoop` | 2400 ms | tắt | tắt |
| `logoEnd` | 800 ms | 160 ms | 0 |

- Curve giữ `standard`, `decelerate`, `accelerate`, `emphasized`.
- Stagger: full 30–40 ms; reduced 0; off 0.

---

## 5. Ma trận ảnh screenshot 0.1.3

Tên tệp trong `docs/screenshots/` (giữ quy ước hiện tại):

| Tệp | Nội dung | Kích thước |
|---|---|---|
| `desktop-home.png` | Home dark, 2 online + 1 offline, có truyền đang chạy | 1280×800 @2x |
| `desktop-home-light.png` | Home light, cùng dữ liệu | 1280×800 @2x |
| `desktop-send.png` | Send một đích, danh sách tệp | 1280×800 @2x |
| `desktop-send-multi.png` | Send 2 đích | 1280×800 @2x |
| `desktop-devices.png` | Devices nhóm Online/Offline | 1280×800 @2x |
| `desktop-diagnostics.png` | Diagnostics chung có gauge số + link rate | 1280×800 @2x |
| `desktop-probe-running.png`, `desktop-probe-done.png` | PeerProbeSheet đang chạy/kết quả | 1280×800 @2x |
| `desktop-notice-success.png`, `desktop-notice-error.png` | Notice success + error; offer banner nằm trong `desktop-offer.png` | 1280×800 @2x |
| `desktop-welcome.png` | Welcome với logo start | 1280×800 @2x |
| `mobile-home.png` | Home dark, online/offline | 390×844 @2x |
| `mobile-home-light.png` | Home light | 390×844 @2x |
| `mobile-send.png` | Send nhiều đích | 390×844 @2x |
| `mobile-devices.png` | Devices nhóm Online/Offline | 390×844 @2x |
| `mobile-diagnostics.png` | Diagnostics chung | 390×844 @2x |
| `mobile-probe-running.png`, `mobile-probe-done.png` | PeerProbeSheet | 390×844 @2x |
| `mobile-notice-success.png`, `mobile-notice-error.png` | Notice + offer | 390×844 @2x |
| `mobile-welcome.png` | Welcome | 390×844 @2x |
| `desktop-pair.png`, `mobile-pair.png` | Pair dialog (giữ, cập nhật UI) | như cũ |
| `desktop-offer.png`, `mobile-offer.png` | Offer dialog (giữ, cập nhật UI) | như cũ |
| `logo-start.webp`, `logo-loop.webp`, `logo-end.webp` | Ảnh động logo, nền tối `#141312` để đọc được ở cả GitHub sáng/tối | 512 px |

- Không đưa toàn bộ 20 ảnh vào README; README dùng 6–8 ảnh tiêu biểu, phần còn
  lại nằm trong `docs/screenshots/` và liên kết.
- Ảnh phải có `v0.1.3` ở diagnostics; nếu chụp trước khi bump version thì chụp
  lại.

---

## 6. Bố cục README đề xuất

```markdown
## Screenshots

<table>
  <tr>
    <td><img src="docs/screenshots/desktop-home.png" alt="SparkDrop desktop home"></td>
    <td><img src="docs/screenshots/mobile-home.png" alt="SparkDrop Android home"></td>
  </tr>
  <tr>
    <td align="center">Windows · nearby devices</td>
    <td align="center">Android · nearby devices</td>
  </tr>
</table>

... (send, diagnostics, devices)

## UI/UX

- **Flat and quiet.** ...
- **Online vs offline.** ...
- **One main action per screen.** ...
- **Diagnostics in two levels.** ...
- **Motion with a switch.** ...
- **Notifications.** ...
- **Logo, start to finish.** ...
- **Accessibility and language.** ...

See [`docs/ui-ux-plan.md`](docs/ui-ux-plan.md) for tokens and motion.
```

Nội dung mô tả UI/UX cần có:

1. Định hướng thị giác: phẳng, viền 1 px, cam `#FF6A1A` ở light, trắng ở dark.
2. Điều hướng: rail 5 mục ≥940 px; bottom bar <940 px; top bar giữ chẩn đoán.
3. Trạng thái thiết bị: Online/Offline bằng chữ + icon + bề mặt; last seen.
4. Chẩn đoán: nút trên thanh trên = mạng chung; icon thiết bị = đo điểm-tới-điểm.
5. Chuyển động: 3 mức; tắt cho máy yếu; tôn trọng `disableAnimations`.
6. Thông báo: in-app notice + ngoài app (Windows/Android); chỉ báo khi cần.
7. Logo: start/loop/end; vector; không dùng GIF trong app.
8. Tiếp cận: WCAG 2.2 AA, focus ring, hit target 44 px, không chỉ dùng màu.
9. i18n: vi mặc định, en; mọi chuỗi mới trong `lib/l10n/*.arb`.

---

## 7. Thứ tự thực hiện và ước lượng

| Bước | Hạng mục | Ước lượng | Phụ thuộc |
|---|---|---:|---|
| 1 | A. Version + CHANGELOG skeleton | 0,5 ngày | — |
| 2 | C. Online/Offline (Rust + Dart + UI) | 2 ngày | A |
| 3 | D. Diagnostics split + probe sheet | 3 ngày | A, C |
| 4 | E. Multi-recipient | 3 ngày | C |
| 5 | F. Motion + scroll + perf | 3 ngày | A |
| 6 | G. In-app notice | 2 ngày | F |
| 7 | I. Text/Paste | 1 ngày | A |
| 8 | J. Logo 3 pha + asset export | 4 ngày | F |
| 9 | H. External notifications | 4 ngày | G, C |
| 10 | B. Screenshots + README + docs | 2 ngày | C–J |
| 11 | K. Test matrix, builds, release | 2 ngày | tất cả |

Tổng: **~26 ngày công** nếu một người làm tuần tự. Có thể rút còn ~18–20 ngày
bằng cách chạy song song B với C/D, I với D, J với G/H. P1 có thể cắt nếu chậm:

- Link rate từ OS (D) — ẩn nếu chưa có.
- Hành động Accept/Decline trên notification Android (H) — chỉ bấm mở app.
- Toast WinRT (H) — fallback balloon.
- Nhãn nhóm "Gửi cùng lúc" (E) — bỏ.

Không cắt: Online/Offline, Diagnostics split, Text/Paste, notice, motion off,
logo 3 pha, screenshot/README.

---

## 8. Kiểm thử và nghiệm thu

### 8.1. Lệnh bắt buộc

```powershell
# Rust (trong core/)
cargo fmt --all -- --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace -- --test-threads=1
cargo build -p sparkdrop-bridge

# Flutter (trong app/)
dart format lib test tool
flutter analyze
flutter test
flutter build windows --debug
flutter build apk --debug

# Ảnh (chạy riêng, không thuộc test suite)
flutter test tool/screenshots/capture_screenshots_test.dart
flutter test tool/logo/export_logo_test.dart
```

- `cargo test` phải `--test-threads=1` theo AGENTS.
- Nếu CMake báo `No target "meshgate"`, xóa `app/build/windows` rồi build lại.

### 8.2. Kiểm thử tự động mới

| Tầng | Nội dung |
|---|---|
| Rust unit | `PeerView` có `last_seen`; sort online/offline; không đổi probe |
| Widget | DeviceCard online/offline; disable gửi/đo |
| Widget | Diagnostics tổng tốc độ; probe sheet theo peer |
| Widget | Send nhiều đích + giới hạn + streams |
| Widget | Motion off → disable animations; lưu/đọc preference |
| Widget | SparkNotice 4 biến thể + action + queue |
| Widget | Text/Paste: clipboard mock, parse nhiều dòng |
| Widget/golden | Logo start/loop/end tại 3 mốc; off tĩnh |
| Unit | NotificationService: tắt, foreground, dedupe |

### 8.3. Ma trận kiểm thử thủ công

| Kịch bản | Windows | Android |
|---|---|---|
| Home có 2 online + 1 offline; nhãn rõ | ✅ | ✅ |
| Gửi tới thiết bị offline bị chặn | ✅ | ✅ |
| Chẩn đoán chung hiển thị tốc độ khi đang truyền | ✅ | ✅ |
| Đo tới từng thiết bị, kết quả/lỗi | ✅ | ✅ |
| Gửi đồng thời 2 đích; hủy 1 phiên | ✅ | ✅ (2 đích) |
| Tắt hiệu ứng: không loop/transition, cuộn mượt | ✅ | ✅ |
| Notice success/error/offer | ✅ | ✅ |
| Thông báo ngoài app khi minimize/background | ✅ | ✅ |
| Bấm thông báo mở đúng màn | ✅ | ✅ |
| Text/Paste, clipboard rỗng, nhiều dòng | ✅ | ✅ |
| Logo start/loop/end ở welcome/kết thúc | ✅ | ✅ |
| Ảnh README đúng 0.1.3, light/dark | ✅ | ✅ |

### 8.4. Đo hiệu năng

- DevTools Performance khi:
  - cuộn History 500 mục;
  - cuộn Home có 6 thiết bị;
  - đang truyền 2 phiên.
- Mục tiêu: không frame > 16 ms trên máy test Windows hiện tại; không tăng RAM
  đáng kể; tắt hiệu ứng giảm CPU rõ rệt.
- Ghi số đo vào `docs/benchmarks.md` nếu có thay đổi đáng kể.

### 8.5. Definition of Done

- [ ] Tất cả lệnh mục 8.1 sạch.
- [ ] Build Windows và APK 0.1.3 thành công.
- [ ] Ảnh 0.1.3 đã commit, README render đúng.
- [ ] `CHANGELOG.md`, `README.md`, `docs/ui-ux-plan.md`, `docs/brand.md`,
      `docs/android.md`, `docs/windows.md` đã cập nhật.
- [ ] Không còn `SnackBar` mặc định trong `lib/features`.
- [ ] Offline có nhãn chữ, không chỉ màu.
- [ ] Chẩn đoán chung không yêu cầu chọn thiết bị.
- [ ] Tắt hiệu ứng được lưu qua lần chạy sau.
- [ ] Logo 3 pha chạy đúng, không nhảy khi start→loop.
- [ ] Không commit file build/`jniLibs`/`target`.

---

## 9. Rủi ro và phương án

| Rủi ro | Mức | Phương án |
|---|---|---|
| Toast Windows cần AUMID/shortcut, bản unsigned dễ fail | Cao | Spike sớm; fallback balloon; ghi rõ trong docs |
| Android notification action khi app bị kill | Cao | Chỉ hứa bấm mở app; action native để P1 |
| Gửi nhiều đích làm nghẽn Wi-Fi/đọc đĩa | Trung bình | Giới hạn 3/2; chia streams; cảnh báo; tài liệu |
| Animation làm chậm máy yếu | Trung bình | 3 mức; tắt thật; đo DevTools; tránh blur/saveLayer |
| `flutter_animate` không tôn trọng `disableAnimations` | Trung bình | Bọc bằng `SparkMotionScope`; kiểm tra từng chỗ |
| Ảnh golden lệch do font/host | Trung bình | Tool chạy riêng, không vào CI bắt buộc; ghi cách chạy |
| `last_seen` làm thay đổi JSON bridge | Thấp | Chỉ thêm field optional; parse có default |
| Đổi `reduceMotion` phá code cũ | Thấp | Giữ getter tương thích, migrate preference |
| Logo 3 pha phức tạp, dễ răng cưa | Trung bình | Vector + test golden; không dùng raster; giữ hình học SVG |
| Phình phạm vi | Cao | Cắt P1 theo mục 7; không thêm 1→N broadcast |

---

## 10. Ngoài phạm vi 0.1.3

- Broadcast 1→N chia sẻ chunk (peer relay) — giữ ở giai đoạn mở rộng.
- macOS/iOS: vẫn tạm hoãn; không build/không tuyên bố kiểm thử.
- Windows 7: không hỗ trợ chính thức; chỉ đảm bảo chế độ tắt hiệu ứng nhẹ.
- Chia sẻ clipboard, tin nhắn, context menu hệ điều hành.
- Lịch sử đo tốc độ bền vững trong SQLite (chỉ lưu map phiên).
- Tuỳ biến theme ngoài light/dark/system.
- Sửa protocol/frame; protocol vẫn v5.

---

## 11. Ghi chú triển khai

- Mọi chuỗi mới phải vào `app/lib/l10n/app_vi.arb` và `app_en.arb`, chạy
  `flutter gen-l10n`.
- Không hard-code màu/kích thước trong `features/`; dùng token.
- Không dùng `unwrap()` trên đường chạy thật ở Rust; lỗi có ngữ cảnh.
- Giữ `unsafe_code = "deny"`.
- Commit theo Conventional Commits:
  - `feat(devices): distinguish online and offline peers`
  - `feat(diagnostics): split network and per-peer probes`
  - `feat(send): send to multiple peers concurrently`
  - `feat(ui): add motion levels and smooth transitions`
  - `feat(notifications): branded in-app notices and system notifications`
  - `feat(send): split path entry into Text and Paste`
  - `feat(brand): vector start/loop/end logo animation`
  - `docs(readme): add 0.1.3 screenshots and UI/UX overview`
  - `chore(release): bump version to 0.1.3`
- Cập nhật `CHANGELOG.md` cho mọi thay đổi người dùng thấy được.
- Trước khi kết thúc: chạy lại mục 8.1 và ghi rõ phần nào đã kiểm chứng, phần
  nào còn là giả định (đặc biệt toast Windows và notification Android trên máy
  thật).
