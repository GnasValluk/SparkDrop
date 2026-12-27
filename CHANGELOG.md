# Changelog

Định dạng theo [Keep a Changelog](https://keepachangelog.com/), phiên bản theo [SemVer](https://semver.org/).

## [Unreleased]

## [0.5.6] - 2026-12-27

### Fixed

- **Android 7–9 nhận tệp trực tiếp vào thư mục hiển thị:** khi đã có
  `WRITE_EXTERNAL_STORAGE` và đích là `Download/SparkDrop` mặc định hoặc cây SAF
  ánh xạ được sang filesystem, Rust ghi thẳng vào đích thay vì ghi vào vùng đệm
  riêng rồi sao thêm một lần và chờ xuất bản. Hàng chờ xuất bản chỉ nhận nguồn
  nằm trong `stagingDir`, nên phiên nhận trực tiếp không bị sao lặp hay xoá nhầm.
  API 29+ và provider SAF không ánh xạ được vẫn dùng luồng vùng đệm → xuất bản.
- **Không mất lựa chọn thư mục nhận trên Android 7:** khi chọn thư mục hoặc xin
  lại quyền lưu trữ, node đang chạy được cập nhật `receive_dir` ngay
  (`force_receive_dir` khi khởi động, `settings_set` sau khi cấp quyền/đổi thư
  mục, Rust đọc đích theo từng phiên nhận). `prepareReceiveDestination` chờ kết
  quả hộp thoại quyền và xin lại được sau lần từ chối trước; URI `raw:/...` và
  đường dẫn SAF ánh xạ có kiểm tra nằm trong gốc volume, còn thư mục ánh xạ không
  ghi được sẽ lùi về vùng đệm thay vì làm mọi phiên nhận thất bại.
- **Android 7–9 gửi tệp đã chọn mà không sao chép trước:** URI của provider bộ
  nhớ ngoài, `file://` và document id `raw:/...` được dùng trực tiếp làm đường
  dẫn gửi khi có quyền đọc (`READ_EXTERNAL_STORAGE`, tối đa API 28), tránh sao
  toàn bộ tệp/thư mục vào `cacheDir/picked/`. Provider khác vẫn giữ đường sao
  tạm dự phòng.
- **Truyền tải nhanh hơn, ít cấp phát hơn:** bộ gửi ACK từng chunk/batch
  (`ACK_BATCH=1`, 10 ms) thay vì gộp hai khung, giữ một handle tệp cho mỗi luồng
  gửi thay vì mở lại từng chunk, đọc/ghép chunk và batch thẳng vào bộ đệm khung
  (bỏ bản sao trung gian), tăng `CONNECT_BURST` lên 32 để đủ kết nối cho 8 luồng
  và kết nối điều khiển, và journal chỉ `sync_data` một lần cho mỗi
  `record_many` thay vì tối đa 32 lần trong một batch. Soak loopback release
  64 MiB × 4 luồng cho thấy ~223–232 MB/s so với ~184–200 MB/s trước thay đổi,
  RSS đỉnh giảm còn ~13 MiB.

### Added

- Kiểm thử `stagedPublishSources` (phiên nhận trực tiếp không vào hàng chờ xuất
  bản) và `Journal::record_many` flush trọn batch 40 bản ghi mà không cần gọi
  `flush()` riêng.

## [0.5.5] - 2026-12-19

### Fixed

- **Android dọn bản sao tạm sau khi xuất bản:** sau khi sao một root sang thư
  mục SAF/MediaStore/`Download`, shell trả `published` (ánh xạ nguồn → đích,
  `external`) và `target`; Rust `receive_relocate` cập nhật `save_path`/`items`
  trong SQLite trước, rồi Dart mới gọi `cleanupPublished` với đúng các nguồn đã
  khớp. Chỉ root nằm trong vùng đệm riêng của ứng dụng và đã được xác minh trong
  phiên hiện tại mới bị xoá; root lỗi hoặc một phần vẫn giữ lại để thử lại.
  Đích SAF/MediaStore/`Download` được đánh dấu `external` nên media không báo
  thiếu sau khi xoá bản tạm; mở tệp/thư mục và lịch sử trỏ đúng đích hiển thị.
  Nút **Lưu vào Downloads** trong lịch sử sao theo từng mục filesystem và bỏ qua
  đích content URI đã hiển thị sẵn.
- **Khôi phục hàng chờ xuất bản sau khi tiến trình bị dừng:** khi khởi động,
  các phiên nhận đã hoàn tất mà mục vẫn nằm trong vùng đệm riêng (ví dụ tiến
  trình bị dừng giữa lúc Rust ghi hoàn tất và Dart kịp lưu hàng chờ) được đưa
  lại vào hàng chờ xuất bản. Hàng cũ không có `items` được giữ nguyên để không
  sao lặp lịch sử trước 0.5.5. Quyền SAF đầy đủ đọc+ghi được ưu tiên khi lưu,
  và thư mục SAF sao dở dang được xoá sạch trước khi thử lại.
- **Chọn thư mục nhận xin lại quyền khi cần:** sau khi người dùng chọn thư mục
  ở màn hình chính, Cài đặt hoặc phần khởi đầu, các phiên chờ xuất bản được thử
  lại ngay và được phép xin lại quyền lưu trữ trên Android 7–9; trước đây lần
  thử lại sau khi từng từ chối quyền không hiện lại hộp thoại.
- **Trạng thái media gọn hơn:** mục còn nguyên không còn badge hay nhãn trạng
  thái; mục bị xoá hoặc thay đổi được gạch ngang tiêu đề, metadata và đường
  dẫn, đồng thời vô hiệu hoá thẻ, nút **Mở** và **Mở thư mục**. Bỏ banner tổng
  hợp và các dòng lý do trên từng mục; bản ghi cũ `unknown` không bị coi là đã
  xoá.
- **Liên kết GitHub trong Cài đặt:** mục **Giới thiệu** có hàng mở
  `https://github.com/GnasValluk/SparkDrop` trên Android, Windows, macOS và
  Linux, kèm thông báo khi không mở được trình duyệt.

### Changed

- Rút gọn và chuẩn hoá chuỗi giao diện vi/en theo giọng chuyên nghiệp hơn; xoá
  `MediaStatusBadge` cùng các chuỗi trạng thái không còn dùng.
- `history` trả thêm danh sách `items` để lịch sử mở và lưu đúng từng mục sau
  khi đường dẫn được chuyển sang đích hiển thị.

### Added

- Kiểm thử Rust cho `receive_relocate` (khớp nguồn, giữ root lỗi, đích
  `external`, `save_path` theo `target`) và `relocate_transfer`.
- Kiểm thử Flutter cho ánh xạ `published`/`target`, `HistoryEntry.items`, trạng
  thái media gọn, khôi phục hàng chờ xuất bản từ lịch sử và kiểm tra URL trước
  khi mở trình duyệt.
- Lần chọn thư mục thủ công thử lại xuất bản kèm `prompt: true` để xin lại
  quyền lưu trữ trên Android 7–9.

## [0.5.4] - 2026-12-18

### Fixed

- **Thứ tự tin nhắn theo thời điểm đến cục bộ:** bảng `messages` (schema v6) thêm
  cột `local_at`; tin gửi dùng `sent_at`, tin nhận dùng thời điểm đến thực trên
  máy này, và danh sách sắp xếp theo `local_at` thay vì đồng hồ của máy gửi.
  Di trú cũ sao lưu `received_at * 1000`; hội thoại hiển thị đúng thứ tự
  `hello` → trả lời → `thấy` kể cả khi đồng hồ hai máy lệch nhau. Lịch sử chat
  và số tin chưa đọc giữ nguyên thứ tự này.
- **Gửi tệp trong hội thoại chỉ hiện một thẻ:** `send` trả về `ActiveTransfer`,
  tệp đính kèm chat được gắn `transfer_id` theo phiên. Bong bóng tin nhắn gộp
  trạng thái trực tiếp, hoàn tất và lỗi của `ActiveTransfer`/`HistoryEntry` vào
  đúng một thẻ theo phiên; các thẻ `ChatReceiptCard`/`TransferCard` trùng bị ẩn
  khỏi dòng thời gian, nên không còn cảnh gửi một tệp ra hai thẻ.
- **Đo đường truyền không còn timeout oan:** timeout của probe được tính theo
  kích thước payload (`probe_timeout_for`: 10 s + 2 s/MiB, tối đa 120 s thay vì
  cố định 2,5 s), `probe_route_with_timeout`, `probe_pass` và `net_test` dùng
  ngân sách chia đúng theo payload. Bài đo 32 MiB trên Wi-Fi chậm không còn bị
  báo `probe route … timed out` / `Đo đường truyền thất bại`.
- **Android 7 lưu tệp đúng thư mục đã chọn:** cây SAF từ
  `com.android.externalstorage.documents` được ánh xạ về thư mục filesystem để
  vẫn ghi đúng thư mục người dùng chọn khi grant lâu dài bị mất sau khởi động
  lại; lựa chọn thư mục không còn bị xoá oan. Khi không thể ghi ra thư mục hiển
  thị (thiếu quyền lưu trữ hoặc grant không ánh xạ được), Dart giữ trạng thái
  `pendingPublishCount`/`publishError`, hiện banner cảnh báo trên màn hình chính
  kèm nút **Chọn thư mục** và phát thông báo trong ứng dụng thay vì chỉ
  `debugPrint`. Media, Lịch sử, Thẻ truyền và nút mở thư mục mở thẳng thư mục
  nhận hiển thị; `FileProvider` mở được thư mục tuỳ chọn trên API ≤ 28.
- **Xuất log trên Android tạo tệp thật nhìn thấy được:** file JSON chẩn đoán tạo
  trong bộ nhớ riêng được sao ra thư mục nhận đã chọn hoặc
  `Download/SparkDrop` công khai qua đường xuất bản có cấu trúc (xin quyền khi
  bấm thủ công). Ứng dụng chỉ báo thành công kèm đường dẫn thư mục hiển thị sau
  khi ghi xong; bị từ chối quyền hoặc lỗi ghi được báo rõ bằng chuỗi vi/en thay
  vì báo thành công rồi không có tệp nào.

### Added

- Chuỗi thông báo vi/en cho lỗi xuất bản tệp nhận và lỗi xuất log.
- Kiểm thử mới: thứ tự tin theo mốc đến cục bộ, gộp một thẻ tệp đính kèm theo
  trạng thái, timeout probe theo payload, ánh xạ đường dẫn xuất log và banner
  lỗi xuất bản trên màn hình chính.

## [0.5.3] - 2026-12-18

### Changed

- **Gửi file một lần không cần ghép đôi từ giao diện:** hội thoại với thiết bị
  chưa ghép đôi có nút **Gửi tệp** bên cạnh **Ghép đôi ngay**; tệp gửi qua
  discovery + TLS ghim fingerprint và máy nhận quyết định qua hộp thoại OFFER.
  Trò chuyện vẫn yêu cầu ghép đôi; tệp gửi tới thiết bị chưa ghép không tạo
  bản ghi chat cục bộ.
- **Định vị lại SparkDrop là không gian chia sẻ riêng trong LAN, không chỉ
  truyền file:** README, mô tả ứng dụng (`app/pubspec.yaml`),
  `docs/ui-ux-plan.md` và landing page (`site/`) nhấn mạnh trò chuyện cục bộ,
  media kiểm chứng trên đĩa, Trung tâm kết nối/chẩn đoán và giao diện đồng
  hồ/khung đặc biệt bên cạnh truyền file lớn có resume. Landing page thêm tab
  ảnh đồng hồ, ảnh minh hoạ hội thoại và media mới, sửa nhãn `sparkdrop://v6`,
  bổ sung FAQ và làm mới ảnh OG.
- **Ảnh chụp mới:** harness `app/tool/screenshots` nạp hội thoại giả để ảnh
  Devices hiển thị bong bóng tin nhắn/tệp đính kèm, thêm ảnh danh sách hội
  thoại mobile và bốn ảnh watch/special-frame (`watch-now`, `watch-devices`,
  `watch-settings`, `watch-wide`); toàn bộ ảnh được render lại.

### Fixed

- **Hiện diện thiết bị ổn định hơn:** discovery đối chiếu lại interface định
  kỳ, giữ thứ tự địa chỉ mới nhất trước và gộp nguồn theo `device_id`; sau 3 s
  im lặng node xác minh bằng probe TLS mutual ghim fingerprint + `PING`/`PONG`
  thay vì chỉ mở cổng TCP. Kết quả probe thất bại đánh dấu offline và chặn bản
  ghi discovery cũ làm thiết bị “sống lại”; bằng chứng sống dùng mốc đơn điệu,
  snapshot tự áp ngưỡng offline 8 s. Khi thiết bị offline hoặc đổi địa chỉ
  chính, học tuyến cũ bị quên để địa chỉ mới không bị đo cũ đè lên.
- **Ghép đôi rồi rời/nhập lại mạng:** lưu ghép đôi lấy địa chỉ từ discovery
  đang online, giữ `paired_at`/`auto_accept`, không để dòng offline ghi đè địa
  chỉ đã nhớ; gửi tới thiết bị đã ghép dùng địa chỉ live khi online và báo rõ
  offline thay vì gửi nhầm đường cũ.
- **Android xuất bản ghi nhận xong ra thư mục người dùng thấy được:** kết quả
  `publishReceived` có cấu trúc (`saved`/`failed`/`error`/`permissionDenied`/
  `warning`), chỉ tính hoàn tất khi xác nhận đủ; Dart giữ hàng đợi bền
  (`pending_receives`/`published_receives`) tự thử lại có backoff kể cả sau
  khởi động lại, chỉ gửi lại root còn thiếu, hỗ trợ đường dẫn một root, cây SAF
  `file://`, quyền lưu trữ cũ Android 7–9 xin sớm và làm mới nhãn thư mục khi
  grant SAF hết hiệu lực. Sao chép một phần được cuộn lại khi lỗi; kết quả
  MethodChannel đang chờ được hoàn tất khi Activity bị huỷ thay vì treo.

## [0.5.2] - 2026-12-17

### Added

- **Giao diện riêng cho đồng hồ thông minh và khung màn hình đặc biệt:** màn
  hình có cạnh ngắn ≤ 300 px (đồng hồ vuông/tròn, bảng nhỏ) hoặc cạnh ngắn
  ≤ 380 px với tỉ lệ dài/ngắn ≥ 2.5 (khung rất hẹp hoặc rất thấp) tự chuyển
  sang `WatchShell` với ba trang vuốt ngang **Hiện tại / Thiết bị / Cài đặt** và
  dải icon gọn; khung rộng đưa dải icon sang cạnh trái. Màn hình tròn đọc
  `isScreenRound` từ Android để thụt đều bốn cạnh khỏi viền; mọi trang đều cuộn
  được nên không tràn ở 200×200, 200×400 hay 400×200. Trang Hiện tại có nút
  Gửi tệp/Ghép đôi, thẻ nhận/từ chối lời mời và tiến độ truyền có tạm dừng/hủy;
  trang Thiết bị có danh sách gọn và sheet chi tiết; trang Cài đặt có chọn giao
  diện, ngôn ngữ, phiên bản và làm mới. Hộp ghép đôi trên đồng hồ dùng mã 6 số
  cỡ lớn, bàn phím số riêng và nút xác nhận SAS lớn; Android khai báo
  `android.hardware.type.watch` không bắt buộc. Điện thoại, máy tính bảng và
  desktop giữ nguyên shell tab/rail.

### Fixed

- **Theo dõi online/offline chính xác và tức thời:** announce multicast tăng
  lên mỗi 1 s trong 10 s đầu và mỗi 2 s sau đó; danh sách online dùng thời điểm
  announce thật thay vì làm mới `last_seen` mỗi tick. Khi peer im lặng quá 3 s,
  node tự kiểm tra bằng một kết nối TCP ngắn tới cổng điều khiển nên mất gói
  multicast (Wi-Fi power save, IGMP snooping) không còn làm thiết bị online
  nhảy offline giả; thiết bị tắt/ngủ được báo offline trong tối đa ~8 s thay vì
  chờ hết cửa sổ discovery. Snapshot tự áp ngưỡng 8 s (không thể kẹt "online"
  nếu vòng discovery đứng), các lần dựng lại hàng peer được tuần tự hóa để
  discovery tick và sự kiện ghép đôi/đo đường không ghi đè nhau, và `last_seen`
  của thiết bị đã ghép đôi được lưu vào trust store nên "thấy lần cuối" đúng
  cả sau khi khởi động lại.

## [0.5.1] - 2026-12-17

### Changed

- **Giao diện trò chuyện trên điện thoại gọn và rõ hơn:** màn hình hẹp hiển thị
  danh sách hội thoại toàn chiều rộng với tiêu đề, nút làm mới và nút **Ghép
  đôi**; chạm vào một thiết bị để mở hội thoại toàn màn hình kèm nút quay lại.
  Mỗi dòng có trạng thái trực tuyến/ngoại tuyến, xem trước tin nhắn và huy hiệu
  chưa đọc. Bố cục hai cột trên máy tính để bàn được giữ nguyên.
- **Hộp thoại ghép đôi rõ ràng hơn:** luôn có hai chế độ chuyển qua lại bằng một
  lần chạm — **Máy này hiện mã** (QR, mã 6 số, địa chỉ) và **Nhập mã máy kia**
  (quét QR, dán liên kết, chọn thiết bị gần đây hoặc nhập địa chỉ + mã 6 số).
  Bỏ trường nhập liên kết QR trùng lặp, dùng token màu/kích thước của giao diện,
  bản địa hóa nhãn mã và thêm hướng dẫn ngắn cho từng bước.
- **Phát hiện thiết bị trực tuyến/ngoại tuyến kịp thời:** announce multicast
  định kỳ rút từ 30 s xuống 5 s; danh sách online chỉ gồm thiết bị được nghe
  trong 12 s gần nhất (bảng vẫn giữ địa chỉ tới 30 s thay vì 90 s). Node giảm
  thời gian chờ trước khi báo offline từ 25 s xuống 6 s, nên máy tắt/ngủ chuyển
  ngoại tuyến trong vài giây; thiết bị đã ghép đôi vẫn giữ địa chỉ đã nhớ còn
  thiết bị lạ hết hạn sẽ bị gỡ.

### Fixed

- **Mô tả phát hành không còn trống:** quy trình phát hành kiểm tra và đính kèm
  ghi chú song ngữ Anh/Việt từ `docs/releases/<tag>.md`; bổ sung ghi chú cho
  v0.5.1 và v0.5.0.

## [0.5.0] - 2026-12-17

### Added

- **Trò chuyện cục bộ giữa thiết bị đã ghép đôi (giao thức v6):** tin nhắn,
  ảnh/video/âm thanh/tệp đính kèm hiển thị dạng bong bóng và thẻ tệp, lịch sử
  lưu trong SQLite (schema v5) trên từng máy, trạng thái Đang gửi/Đã gửi/Gửi
  lỗi kèm nút Thử lại, xoá từng tin nhắn hoặc cả hội thoại, đánh dấu đã đọc và
  huy hiệu chưa đọc trên danh sách thiết bị. Tin nhắn đi trên kênh control mutual
  TLS (`CHAT`/`CHAT_ACK`, capability `CAP_CHAT`); chỉ thiết bị tin cậy mới gửi
  nhận, trùng `message_id` được bỏ qua. Thêm tùy chọn thông báo **Tin nhắn mới**
  trong Cài đặt và thông báo trong ứng dụng mở thẳng hội thoại.
- **Ghép đôi và nhãn tin cậy ngay trong danh sách thiết bị/hội thoại:** thiết bị
  đã ghép đôi có nhãn **Tin cậy**, thiết bị lạ có nhãn **Chưa ghép đôi** kèm nút
  **Ghép đôi ngay** mở hộp thoại PIN/QR; thiết bị chưa ghép đôi chỉ thấy lời nhắc
  ghép đôi thay vì ô soạn tin.
- **Gửi nhiều tệp và nhiều lần gửi song song:** một lệnh gửi có thể chạy tối đa 4
  đường cùng lúc (mỗi đường 2 luồng, `session_id` riêng) và vẫn gộp thành một
  dòng tiến độ; gửi tiếp trong lúc phiên trước đang chạy không còn bị chặn.
- **Lời chào theo buổi trên tab SparkDrop:** tiêu đề có logo và câu chào theo
  giờ kèm tên thiết bị (`Chào buổi sáng/trưa/chiều/tối, <tên>`); tab Trang chủ
  đổi tên thành SparkDrop.
- **Landing page (`site/`)**: trang giới thiệu tĩnh với hero, tính năng, ảnh
  chụp Windows/Android có lightbox, sơ đồ bảo mật LAN, thẻ tải bản phát hành,
  khối CLI và FAQ. Trang tự host Inter/JetBrains Mono, có giao diện sáng/tối,
  menu mobile và tôn trọng `prefers-reduced-motion`.
- **GitHub Pages**: workflow `.github/workflows/pages.yml` xuất bản `site/` lên
  <https://gnasvalluk.github.io/SparkDrop/> mỗi khi `main` thay đổi trong `site/`.

### Changed

- **Giao thức nâng lên v6:** thêm frame `0x0F` (`CHAT`/`CHAT_ACK`), capability
  `CAP_CHAT`, `ChatMessage`/`ChatAttachment`; `HELLO` gửi
  `min_supported_version = 6` nên thiết bị v5 bị từ chối trước `OFFER`. Kho dữ
  liệu nâng schema v4 → v5 với bảng `messages` và chỉ mục theo thiết bị/thời
  gian. Chi tiết ở `docs/protocol.md`.
- **Tối ưu truyền tệp:** mặc định bắt đầu 4 luồng, gộp ACK theo lô 2 và gửi mỗi
  50 ms thay vì chờ lâu hơn; máy nhận phục vụ nhiều phiên đến song song qua một
  listener và định tuyến kết nối data theo `session_token`; lệnh hủy từ một phía
  được truyền qua kênh control để phía kia dừng ngay thay vì tiếp tục tải.
- **Discovery chịu được khoảng trống ngắn:** thiết bị đã tin cậy giữ trạng thái
  online tối đa 25 s khi vắng gói discovery, sau đó chuyển offline nhưng vẫn giữ
  địa chỉ đã nhớ trong danh sách thay vì biến mất; thiết bị lạ hết hạn sẽ bị gỡ.
  Làm mới discovery không xóa trắng danh sách khi không có snapshot.
- **Danh sách thiết bị gọn hơn:** bỏ nút hành động ghép đôi riêng trên từng
  dòng, gộp nhãn tin cậy và nút ghép đôi inline; hội thoại chỉ mở ô soạn tin cho
  thiết bị tin cậy.

### Fixed

- **Hủy phiên không còn lệch hai phía:** bên gửi nhận `CANCEL` từ máy nhận sẽ
  kết thúc với `CANCELLED` và không tự kết nối lại; máy nhận nhận `CANCEL` từ
  bên gửi cũng dừng và đóng phiên. Khi phiên đang đứt và chờ kết nối lại, lệnh
  hủy được xử lý trong khoảng 100 ms thay vì giữ journal tới hết cửa sổ chờ.
- **Thiết bị không còn biến mất sau một nhịp mất kết nối ngắn:** địa chỉ đã lưu
  của thiết bị tin cậy được hợp nhất với địa chỉ discovery, nên vẫn gửi/ghép lại
  được khi mDNS/UDP chậm cập nhật.
- **Chọn thư mục nhận trên Android 7–9:** không còn yêu cầu quyền bộ nhớ cũ
  (`WRITE_EXTERNAL_STORAGE`) khi đã chọn thư mục SAF, nên từ chối quyền vẫn lưu
  đúng vào thư mục đã chọn. Quyền SAF được giữ lại qua lần mở lại ứng dụng kể
  cả khi picker chỉ trả cờ quyền thiếu; provider không hỗ trợ cấp lâu dài vẫn
  dùng được trong phiên hiện tại. URI thư mục con được chuẩn hoá theo dạng tree
  để thư mục lồng nhau ghi được, và MIME được lấy theo bảng của Android để
  provider không tự thêm đuôi tệp. Bấm huỷ picker không còn hiện thông báo
  “thiết bị không có trình chọn thư mục”.

## [0.4.0] - 2026-12-16

### Added

- **Ba tab: Trang chủ · Thiết bị/Đa phương tiện · Cài đặt.** Cửa sổ rộng dùng
  `NavigationRail` 3 mục, cửa sổ hẹp dùng bottom `NavigationBar`; bỏ nút Cài
  đặt riêng trên top bar và các màn phụ vẫn mở được từ Cài đặt.
- **Trang chủ dạng bảng điều khiển:** trạng thái máy, thư mục nhận, việc đang
  chạy (yêu cầu nhận, phiên truyền), lưới thiết bị gần đây và 4 tệp nhận gần
  nhất; không lặp lại toàn bộ màn hội thoại.
- **Tab Đa phương tiện có kiểm chứng tệp:** mỗi phiên nhận hoàn tất lưu tên,
  đường dẫn, kích thước và mtime từng mục cấp cao nhất vào SQLite (schema v4,
  cột `items`); lệnh node `media_list` trả trạng thái **Còn nguyên / Đã xoá /
  Đã thay đổi / Chưa xác minh** như lịch sử tải xuống của trình duyệt. Có banner
  tổng hợp, đường dẫn đã lưu, mở tệp/thư mục và xoá bản ghi (`history_remove`,
  không xoá tệp).
- **Gửi file như nhắn tin:** composer đính kèm tệp/thư mục/đường dẫn/dán; lịch
  sử phiên hiển thị dạng bong bóng nhận/gửi/lỗi (`ChatReceiptCard`).
- **Yêu cầu nhận inline:** thẻ `IncomingOfferCard` hiện ngay trong hội thoại
  của thiết bị gửi với nút Nhận/Từ chối; chỉ tự nhận từ thiết bị tin cậy có bật
  auto-accept. Desktop không còn tự bật hộp thoại yêu cầu nhận.
- **Kết thúc phiên tạm thời:** xác nhận trước khi kết thúc; hủy giao dịch đang
  chạy, từ chối yêu cầu đang chờ và xóa lịch sử của thiết bị đó khỏi SQLite
  qua lệnh node `history_clear` (và `TrustStore::clear_transfers`).
- **Mặc định nhận vào thư mục công khai:** desktop dùng `Downloads/SparkDrop`
  (fallback nhãn thống nhất `kDesktopReceiveFolderLabel`); Android công bố từ
  vùng đệm riêng sang `Download/SparkDrop` hoặc thư mục SAF đã chọn.

### Changed

- **Chuyển tab tức thời, giữ nguyên trạng thái từng tab:** ba tab giờ là ba
  branch của `StatefulShellRoute.indexedStack`. Chọn tab chỉ đổi index của
  `IndexedStack` trong một frame — không đẩy route, không cross-fade hai trang
  đầy đủ (thứ làm màn hình tối đi ở giữa và rớt frame trên GPU yếu), và không
  phát lại animation vào màn. Rời tab rồi quay lại vẫn giữ vị trí cuộn, thiết bị
  đang chọn và segment Đa phương tiện; tab chỉ được dựng ở lần mở đầu tiên.
- **Chuyển màn phụ mượt hơn:** `SparkMotion.page` từ 320 ms còn 240 ms, một
  fade + nhích lên 1,4 % trên một curve; bỏ lớp opacity phủ toàn trang bên dưới.
  Transition không còn tạo `CurvedAnimation` mỗi tick (mỗi lần tạo lại gắn thêm
  một status listener vào route animation mà không gỡ), và mỗi trang nằm trong
  `RepaintBoundary` riêng.
- **Bớt rebuild khi node không đổi:** `poll` (2 lần/giây) so sánh payload thô với
  lần trước và bỏ qua cập nhật state khi không có gì thay đổi, thay vì đánh thức
  mọi màn hình đang theo dõi node hai lần mỗi giây.
- **Điều hướng:** danh sách thiết bị tin cậy chuyển sang `/trusted` (mở từ Cài
  đặt); `/devices` là tab hội thoại + đa phương tiện. Thiết bị đang chọn dùng
  chung `selectedPeerProvider` giữa Trang chủ và tab Thiết bị.
- **Màn phụ có thanh quay lại:** `/trusted`, `/history` và `/transfers` được bọc
  trong `SubPageScaffold` (`Scaffold` + thanh 56 px có nút quay lại) thay vì dựa
  vào `Scaffold` của shell; cũng sửa lỗi thiếu `Material` cho `InkWell` sau khi
  các màn này rời khỏi shell. Thông báo ghép đôi mở `/trusted`.
- **Cài đặt có tiêu đề trang** thay vì bắt đầu bằng nhóm cài đặt đầu tiên.
- **Card tự responsive:** `DeviceCard`, `TransferCard`, `IncomingOfferCard`,
  `ChatReceiptCard`, `ConversationPeerTile`, `MediaView` đo bề rộng chính card
  bằng `LayoutBuilder` + token `SparkCardSize`/`SparkSizes`/`SparkBreakpoints`;
  theme dùng nút pill và token bán kính/khoảng cách mới.
- **Notice mở đúng ngữ cảnh:** thông báo yêu cầu nhận, tiến độ và hoàn tất điều
  hướng về `/` thay vì `/transfers`.
- **Tài liệu thiết kế:** cập nhật `docs/ui-ux-plan.md` theo mô hình ba tab, media
  kiểm chứng trên đĩa, phiên tạm thời và card responsive.
- **Ảnh chụp màn hình:** bộ ảnh desktop/mobile được dựng lại theo luồng mới —
  Trang chủ, Thiết bị/hội thoại, Đa phương tiện, Cài đặt và Gửi — và README dẫn
  thẳng các ảnh đó.

### Fixed

- **Thanh segment của tab Thiết bị tràn trên điện thoại:** `Row` không co giãn
  nên nhãn **Đa phương tiện** bị cắt ở mép phải và `RenderFlex` tràn 46 px ở
  390 px. Hai segment giờ nằm trong `Flexible`, nhãn một dòng có ellipsis; đã
  quét 320/360/390/414 px cho toàn bộ route, không còn overflow.
- **Tab đổi được giữ nguyên state:** trước đây chuyển tab đẩy route mới nên
  mỗi lần quay lại tab cũ, danh sách hội thoại dựng lại từ đầu và mất vị trí
  cuộn. Với branch `IndexedStack`, mỗi tab chỉ dựng một lần.

## [0.3.1] - 2026-12-10

### Added

- **Chọn thư mục nhận trên Android:** màn hình chào mừng và Cài đặt có nút
  chọn thư mục đích qua SAF; quyền ghi được giữ lâu dài nên thiết lập sống qua
  các lần mở ứng dụng. Mặc định là `Download/SparkDrop`.
- **Tự sao tệp nhận vào thư mục công khai:** sau khi phiên nhận xong, ứng dụng
  sao nội dung từ vùng đệm riêng sang cây SAF đã chọn hoặc `Download/SparkDrop`
  để trình quản lý tệp thường thấy được, thay vì nằm trong
  `Android/data/...` bị ẩn.
- **Lịch sử nhận đầy đủ hơn:** phiên nhận được ghi vào lịch sử ngay khi chấp
  nhận lời mời, không chỉ khi hoàn tất; phiên bị ngắt được đóng thành
  `failed`/`cancelled` kèm số byte đã nhận thay vì biến mất.
- **Mở tệp từ lịch sử:** bấm vào một dòng nhận đã xong hoặc nút “Mở vị trí” để
  mở tệp/thư mục đã lưu.
- **Phiên bản ứng dụng trên card thiết bị:** discovery phát thêm phiên bản qua
  trailer `SDV1` (multicast) và TXT `app` (mDNS); card và danh sách thiết bị
  hiển thị `v0.3.1` khi thiết bị kia gửi kèm. Peer cũ vẫn tương thích.

### Fixed

- **Android 7 / smartwatch báo dừng khi chọn thư mục:** picker SAF thiếu
  `DocumentsUI` hoặc từ chối intent không còn làm ứng dụng dừng; ứng dụng trả
  về thư mục mặc định và tiếp tục chạy.
- **Mã yêu cầu quyền bị trùng:** xin quyền thông báo và quyền ghi bộ nhớ dùng
  hai mã khác nhau nên kết quả không còn bị xử lý nhầm.

## [0.3.0] - 2026-12-10

### Added

- **Apple build:** Windows, Android, macOS và iOS cùng dùng một lõi Rust. Xcode
  build phase tự build bridge: `.dylib` cho macOS, static library link vào
  Runner cho iOS. Xem `docs/apple.md`.
- **Workflow `Apple builds`:** chạy trên mỗi push vào `main`, pull request đụng
  mã Apple và chạy tay từ tab Actions. Artifact `ios-simulator-app` (`Runner.app`)
  dùng để thử trên Appetize.io, artifact `macos-app` là `SparkDrop.app` universal.
- **Workflow `Release`:** build đủ Windows, Android, macOS, iOS Simulator và
  gắn tất cả vào release khi push tag `v*` hoặc chạy tay với tag có sẵn.
- **Hồ sơ cộng đồng:** `CODE_OF_CONDUCT.md`, `NOTICE`, issue form, pull request
  template và `CODEOWNERS`.
- **Log xoay vòng:** node ghi `<store>/logs/sparkdrop.log` (4 MiB, giữ một bản
  `.1`) cho mọi mốc của tầng phiên: chấp nhận, resume, mất kết nối, bỏ cuộc, lỗi
  phía nhận. "Xuất chẩn đoán" kèm 2.000 dòng log gần nhất trong file JSON.
- **Tài liệu quảng cáo:** `docs/promo/` gồm animatic 28 s, ảnh bìa, cutout,
  storyboard và gói demo 12 bước dựng từ giao diện thật; dựng lại bằng
  `scripts/render-promo.ps1`.

### Fixed

- **Truyền dài không còn "gần xong lại lỗi":** cửa sổ reconnect tính từ byte tiến
  độ cuối cùng thay vì từ lúc bắt đầu, nên phiên 1,5 GB chạy 30 phút vẫn resume
  được khi rớt ở 92 %. Bên nhận chờ 10 phút không tiến độ thay vì 10 phút từ lúc
  bắt đầu.
- **"Tiếp tục" luôn thất bại:** khi bên nhận không còn journal, bên gửi tự gửi
  lại từ đầu với cùng `session_id` và thẻ truyền báo "đã gửi lại từ đầu" thay vì
  kẹt ở `no durable state for this session`.
- **Lỗi phía nhận không còn hiện thành `10054`:** đĩa, path và hash được gửi
  bằng `ERROR` trên kênh control trước khi đóng phiên; lỗi mạng vẫn được để
  reconnect như cũ.

### Changed

- iOS nhận file vào `Documents/SparkDrop` (hiện trong Files app) và lưu
  identity/CSDL trong `Library/Application Support/SparkDrop`.
- macOS dùng `~/Library/Application Support/SparkDrop` cho identity và CSDL;
  bỏ App Sandbox để multicast discovery hoạt động khi phát hành ngoài App Store.
- README, mô tả và topic của repo cập nhật theo bốn nền tảng.

## [0.2.3] - 2026-12-06

### Fixed

- **Trang Gửi không còn trắng trang:** thanh "Gửi" ở cuối màn hình đã co đúng
  chiều cao thay vì chiếm toàn bộ cửa sổ, nên phần chọn tệp và danh sách thiết bị
  hiển thị trở lại khi mở từ thẻ thiết bị.
- **Thanh điều hướng không còn nháy xám:** mục trên thanh bên và các bộ chọn
  chuyển nền bằng độ mờ của chính màu nền thay vì màu trong suốt đen, nên rê
  chuột hay bấm đổi tab không còn lóe một khung xám tối giữa lúc chuyển.

## [0.2.2] - 2026-12-05

### Added

- **Kiểm tra mạng cục bộ:** màn Chẩn đoán có thêm bài đo chạy ngay trên máy,
  không cần thiết bị thứ hai. Chọn loopback hoặc từng đường mạng (Wi-Fi,
  Ethernet, USB, hotspot) và xem thông lượng/độ trễ ngay trên màn hình.
- **Nút đo nhanh trên thẻ thiết bị:** trang chủ có lại nút đo đường truyền cho
  từng thiết bị đang online, mở đúng hộp đo TLS như trang Thiết bị.

### Changed

- **Thanh điều hướng mượt hơn:** app không còn dựng lại toàn bộ khung mỗi 500 ms;
  lớp phủ khi rê/bấm dùng màu thương hiệu thay vì xám, hết nháy khi chuyển tab.
- **Chuyển trang có vào/ra:** các nhánh tab và màn hình đẩy mới có hiệu ứng mờ dần
  và trượt nhẹ, tôn trọng cài đặt giảm chuyển động.
- **Thông báo trong app gọn và rõ hơn:** thanh màu theo loại, bố cục tiêu đề/nội
  dung/hành động thống nhất, nút đóng và hành động dễ bấm hơn.

### Fixed

- **Thiết bị không còn nháy online/offline:** refresh sau khi đo đường hoặc đổi
  tin cậy giữ nguyên trạng thái online, và tiến trình nền tiếp tục phát multicast
  định kỳ thay vì chỉ phát một lần lúc khởi động.
- **Truyền thư mục hiển thị đúng dung lượng:** ước lượng đệ quy được gửi kèm
  OFFER, nên phía nhận thấy đúng tổng byte ngay từ đầu thay vì 0 KB; tổng cũng
  tự tăng theo dữ liệu thực khi cần.

## [0.2.1] - 2026-12-05

### Added

- **Thông báo đầy đủ trên Windows và Android:** yêu cầu xác nhận nhận tệp, lúc
  dữ liệu bắt đầu tới, hoàn tất, thất bại, ghép đôi thành công và yêu cầu xác
  nhận mã SAS khi ghép đôi. Bấm thông báo mở đúng màn hình trên cả hai nền tảng.
- **Công tắc thông báo mới:** bật/tắt riêng "Bắt đầu truyền" và "Yêu cầu ghép
  đôi" trong Cài đặt → Hệ thống, độc lập với lời mời nhận và kết quả.
- **Android:** thêm kênh `sparkdrop_pairing` độ ưu tiên cao, mỗi sự kiện dùng id
  theo phiên nên nhiều lời mời không ghi đè nhau; xóa thông báo sự kiện không
  đụng notification tiến trình nền.
- **Windows:** balloon nhận `route` và chuyển hướng khi người dùng bấm; thêm
  kiểu `started`/`pairing` cho icon và âm thanh phù hợp.

### Changed

- **Luồng gửi một màn hình:** chọn tệp ngay trên trang chủ rồi chạm thiết bị
  trong sheet "Gửi tới thiết bị" là phiên bắt đầu luôn; trang Gửi riêng chỉ còn
  cho nhiều đích. Bỏ các công tắc trang trí và nút phụ trên header.
- **Chẩn đoán một chạm:** bỏ bộ chọn 8/32/128 MiB; mỗi thiết bị có nút Đo với
  payload cố định 32 MiB và kết quả hiện ngay trong hàng, kèm link đã dùng. Ghi
  rõ bài đo chỉ gửi byte thử qua TLS trong RAM, không tạo tệp và không vào lịch
  sử; chi tiết link/interface/logs chuyển vào mục thu gọn.

### Fixed

- Thông báo hoàn tất/thất bại không còn bị bỏ khi phiên ngắn kết thúc giữa hai
  lần poll; thêm notice trong app cho hoàn tất và lỗi, và hộp nhận tệp dùng
  root navigator nên luôn hiện khi cửa sổ đang mở.

## [0.2.0] - 2026-12-04

### Added

- **Tự chọn đường và đề xuất:** điểm tổng hợp từ tốc độ, độ ổn định, độ trễ và
  loại link; nhãn **Đề xuất / Nhanh nhất / Ổn định nhất** kèm lý do lấy từ Rust.
  Ghim đường theo từng thiết bị hoặc quay lại tự động; route thất bại tạm thời
  bị hạ ưu tiên nhưng vẫn giữ làm phương án cuối.
- **Trung tâm kết nối:** màn mới liệt kê đường đang có (Wi-Fi, Ethernet, USB,
  hotspot, Wi-Fi Direct) với IP/SSID/băng tần/kênh/tốc độ adapter, route tới
  từng thiết bị, đổi/ghim đường, đo lại và nút mở cài đặt mạng của hệ điều hành.
- **QR và IP thủ công theo link:** chọn link phát QR; IP thủ công chấp nhận IPv4,
  IPv6 và `host:port`, mặc định cổng 47200; thiết bị lạ vẫn phải ghép PIN/SAS.
- **Wi-Fi Direct (Android ↔ Android):** tạo/tham gia nhóm qua `WifiP2pManager`,
  QR dùng IP nhóm; không tin nhóm mặc định, vẫn TLS + SAS.
- **Hồ sơ truyền:** tự động, Wi-Fi yếu, LAN nhanh hoặc tùy chỉnh; số luồng và
  chunk thích nghi theo hồ sơ.
- **Thông tin link trên desktop:** Windows đọc adapter qua `GetAdaptersAddresses`
  để hiển thị loại link, tốc độ liên kết và mở Mobile Hotspot settings.
- **Nhiều đường kết nối cho mỗi thiết bị:** danh sách thiết bị công bố mọi địa
  chỉ đã thấy (`addresses[]` kèm loại link, interface và độ ưu tiên); gửi và đo
  đường truyền thử lần lượt từng đường, tự chuyển khi đường đầu không nối được.
  Địa chỉ gần nhất được lưu vào SQLite (schema v3) nên vẫn gửi được khi UDP/mDNS
  bị chặn trên USB, hotspot hoặc Wi-Fi Direct.
- **Tốc độ và thời gian còn lại thật:** tốc độ tính trên cửa sổ 1,5 giây và giữ
  2 giây, ETA theo tiến trình thực; thẻ truyền phân biệt "Đang kết nối", "Đang
  chờ dữ liệu" và "Kết nối có vẻ chậm" thay cho "—" giả.

### Changed

- Danh sách thiết bị tự làm mới mỗi 500 ms khi có phiên chạy; chẩn đoán có thêm
  `links[]` (loại link, interface, SSID, băng tần, kênh, tốc độ adapter) và
  sparkline 60 giây để hiển thị đường đang dùng.
- Thẻ truyền hiện chip đường (`USB · 38 MB/s`) và snackbar "Đã chuyển sang …"
  khi failover; trang Gửi hiện chip đường và nút đổi đường trước khi gửi.
- Cài đặt có công tắc tự chọn đường và bộ chọn hồ sơ truyền.
- Protocol giữ **v5**; chỉ thêm field FFI/JSON và field `kind` tùy chọn trong QR.
- Bộ ảnh README được chụp lại theo UI 0.2.0: Trung tâm kết nối, chip đường,
  nhãn đề xuất và bố cục thiết bị trên mobile.

### Fixed

- Logo animation: tia sáng bị cắt trong hình tròn của mark và đi phía sau ngôi
  sao, nên không còn bay ra ngoài logo hoặc phủ lên ngôi sao.
- Hàng thiết bị trên mobile chuyển sang bố cục dọc khi hẹp; chip đường và nút
  hành động không còn tràn ngang. Nút chia sẻ trong Trung tâm kết nối dùng icon
  trên màn hẹp.

## [0.1.3] - 2026-12-04

### Added

- **Trạng thái online/offline rõ ràng:** mỗi thiết bị có pill trạng thái, thiết bị
  offline bị làm mờ và hiện "Đã thấy … trước"; trang chủ và trang Thiết bị tách
  thành hai nhóm Online / Thiết bị đã biết. Gửi và đo đường truyền bị vô hiệu khi
  thiết bị offline.
- **Gửi đồng thời nhiều thiết bị:** chọn tối đa 3 thiết bị trên desktop và 2 trên
  Android; mỗi đích là một phiên Rust độc lập với tiến trình, tạm dừng và hủy
  riêng. Ngân sách luồng được chia theo số đích.
- **Chẩn đoán tách lớp:** màn hình mạng hiển thị tổng thông lượng đang chạy, đỉnh,
  tách gửi/nhận và danh sách thiết bị online; đo từng thiết bị nằm trong sheet
  riêng với payload 8/32/128 MiB (mặc định 32 MiB).
- **Ba mức chuyển động:** Đầy đủ / Nhẹ / Tắt, lưu vào preferences. Mức Tắt không
  tạo ticker và tôn trọng cờ giảm chuyển động của hệ thống.
- **Thông báo trong app thống nhất:** component notice dùng chung cho thành công,
  cảnh báo và lỗi; lỗi giữ trên màn hình cho tới khi người dùng đóng.
- **Text và Paste tách riêng:** nút Text mở dialog nhập nhiều dòng, nút Paste đọc
  clipboard ngay; drop zone và ô đường dẫn đều có hai hành động độc lập.
- **Logo 3 pha vector:** start → loop → end dùng cùng `CustomPainter`, tự động
  chuyển sang loop, có nút phát lại trong Settings > Giới thiệu và pha kết thúc
  nhỏ khi một phiên truyền hoàn tất.
- **Thông báo ngoài app nhiều kênh (Android):** kênh riêng cho lời mời nhận, kết
  quả truyền và tiến trình nền; bấm thông báo mở đúng màn hình. Windows đặt
  AppUserModelID ổn định và dùng balloon theo loại sự kiện.
- Tuỳ chọn thông báo con: lời mời nhận, hoàn tất/lỗi, chỉ khi chạy nền; lưu qua
  lần khởi động.

### Changed

- README có mục Screenshots và UI/UX; ảnh chụp được tạo lại ở 1280×800 và
  390×844 @2x, có light/dark, đa đích, probe và notice.
- Ảnh động logo trong tài liệu được render từ vector thay cho raster 256 px.

### Fixed

- Điều hướng `/send?device=a,b` tạo state mới để danh sách đích không bị giữ lại
  từ lần mở trước.
- Cửa sổ hẹp không còn tràn khi thêm nút Text/Paste vào drop zone.
- Bỏ import thừa và giữ `flutter analyze` sạch trên toàn bộ app, gồm công cụ chụp
  ảnh.

## [0.1.2] - 2026-12-03

### Added

- Gửi file cho thiết bị cùng mạng mà **chưa ghép đôi**: bên gửi chỉ cần chọn
  thiết bị đang hiện trong danh sách, bên nhận vẫn thấy hộp thoại chấp nhận/từ
  chối như LocalSend. TLS vẫn được ghim vào fingerprint thiết bị quảng bá qua
  discovery; không cần ghép đôi cho một lần gửi.
- Android/iOS: nút **Quét mã QR** trong hộp thoại ghép đôi, quét xong tự bắt
  đầu ghép đôi. Desktop dùng nút **Dán liên kết** từ clipboard.
- Hộp thoại ghép đôi gợi ý các thiết bị đang online để điền sẵn địa chỉ, không
  phải gõ IP thủ công; danh sách thiết bị cũng có nút ghép đôi nhanh.
- Hộp thoại nhận file và banner trên trang chủ hiển thị tên thiết bị gửi, kể cả
  khi chưa ghép đôi.

### Changed

- Android thêm quyền `CAMERA` (không bắt buộc phần cứng) cho tính năng quét QR.

### Fixed

- **Tự động nhận** giờ chỉ áp dụng cho thiết bị đã ghép đôi. Trước đây bật tùy
  chọn này sẽ nhận cả đề nghị từ thiết bị lạ; thiết bị lạ giờ vẫn được hỏi
  chấp nhận/từ chối.

## [0.1.1] - 2026-12-03

### Fixed

- Windows: **Đặt lại ứng dụng** and **Gỡ cài đặt ứng dụng** now work. The
  PowerShell helper was started as a detached child and never ran once the app
  exited, so the app closed without deleting or reopening anything. It now runs
  as a normal child that survives the parent, and deletion retries while files
  are still locked. Close SparkDrop before running the 0.1.1 installer.

## [0.1.0] - 2026-12-03

### Added

- Settings: reset the app (identity, trusted devices, history and preferences)
  and uninstall it, each behind a confirmation dialog. Received files in
  Downloads are kept.
- Android: first-run state now lives in SharedPreferences, so a reset returns
  to the welcome screen and a fresh install never skips setup.
- Android: system uninstall sheet and a clean restart after resetting.
- Android: the APK now ships `armeabi-v7a` (32-bit ARM) in addition to
  `arm64-v8a` and `x86_64`.

### Changed

- Welcome screen is now a plain setup panel: the time-of-day greeting is gone
  and the copy is shorter and more direct.
- Refined Vietnamese and English copy across the welcome, settings and
  diagnostics screens.

### Fixed

- Windows maintenance helper now waits for the app process before deleting
  app data, and only removes a custom install folder when it is a dedicated
  SparkDrop directory containing nothing but the app bundle.

## [0.1.0-beta.2] - 2026-12-03

### Added

- Windows: first-run welcome screen with animated logo, greeting, language and
  theme pickers, install-folder selection and an optional Desktop shortcut.
- Windows: `scripts/package-windows.ps1` builds one downloadable `.exe` that
  extracts the release bundle and launches SparkDrop; later runs prefer the
  folder recorded during onboarding.
- Send/Home: paste one or more file/folder paths directly from the clipboard,
  including quoted paths copied from Explorer.
- Shell preferences (`%APPDATA%\SparkDrop\preferences.json`) persist theme,
  locale, first-run state, install folder and shortcut choice.
- Settings: "Create Desktop shortcut" action.

### Changed

- Light theme now uses the vivid brand orange (`#FF6A1A`) for primary buttons
  with dark ink labels, and `#D64000` for links/icons, on near-white neutrals
  without the beige cast. The dark theme stays monochrome.

### Fixed

- Starting `sparkdrop.exe` while SparkDrop is already running now focuses the
  existing window through a single-instance mutex instead of starting a second
  engine that fights over the node port and tray icon.
- The single-file launcher now upgrades the recorded install folder when the
  bundled version differs, so running a newer `.exe` no longer starts the old
  copy.

## [0.1.0-beta.1] - 2026-12-03

### Added

- Khung Cargo workspace: `sparkdrop-proto`, `-net`, `-engine`, `-store`, `-api`, `-cli`.
- Frame codec v1 với kiểm tra giới hạn trước khi cấp phát + unit test.
- Control message v2 (postcard): HELLO/OFFER/ACCEPT/FILE_DONE/SESSION_DONE/ERROR/PING.
- Mutual TLS 1.3 với chứng chỉ tự ký, fingerprint pinning và identity bền vững.
- CLI `send` / `receive` một file, hash BLAKE3 theo chunk + digest toàn file.
- N kết nối dữ liệu với `session_token` + `DATA_HELLO`/`DATA_READY`; mọi kết nối
  phải dùng cùng chứng chỉ với kết nối control.
- `CHUNK_ACK` gộp (2 chunk hoặc 250 ms), giới hạn in-flight `2 × chunk_size`
  mỗi kết nối và hàng đợi chunk dùng chung.
- Số luồng thích ứng: bắt đầu 2, thử thêm tới 8 (desktop) / 4 (mobile), bỏ luồng
  nếu throughput không tăng ≥ 10%. CLI có `--streams <n>` để cố định.
- Engine: chunk sizing, hash, path policy chống traversal và tên Windows không hợp lệ.
- Engine: `ChunkLayout`, `InFlight`, `AdaptiveStreams` thuần, có unit test.
- M3: `OFFER` chỉ còn tóm tắt; manifest theo trang tối đa 1.000 mục, `file_id`
  tuần tự, hỗ trợ file, thư mục rỗng và giới hạn 5.000.000 mục/phiên.
- M3: batch file nhỏ hơn 256 KiB (tối đa 4 MiB hoặc 4.096 file/batch) với
  codec phòng thủ `encode_batch`/`decode_batch`.
- M3: ghi batch qua pool 8 luồng cố định, ghi trực tiếp vào đích và gộp
  `FILES_DONE` để tránh một frame control/fsync cho mỗi file nhỏ.
- M3: truyền cả cây thư mục, tạo thư mục đích, khôi phục `mtime` file/thư mục,
  kiểm tra dung lượng trống và `max_items` trước khi nhận.
- M3: chính sách trùng tên `rename` (mặc định), `overwrite`, `skip`,
  `skip-identical`; CLI có `--overwrite`, `--skip`, `--skip-identical`.
- M3: session digest BLAKE3 trên toàn bộ digest file theo thứ tự manifest.
- M4: protocol v4 với `session_id`, cờ `resume` trên `OFFER`/`ACCEPT`,
  `RESUME_QUERY`/`RESUME_STATE` theo trang và capability `resume`.
- M4: journal append-only theo phiên tại `.sparkdrop-state/<session>.journal`
  (checksum từng bản ghi, bỏ qua đuôi ghi dở), lưu đích/`skip`, hash từng chunk
  và digest file đã xong; resume được cả sau khi khởi động lại.
- M4: resume xác minh lại tối đa 16 chunk cuối mỗi file trước khi tin journal;
  thiếu `.sparkdrop-part` hoặc hash lệch thì nhận lại file.
- M4: tự kết nối lại khi mất mạng, backoff 1, 2, 4 … 30 s trong 5 phút; lỗi
  TLS/fingerprint không thử lại; báo `reconnects`/`wire_bytes` trong kết quả.
- M4: `PAUSE`/`RESUME`/`CANCEL` qua API `SessionCommand`/harness; `CANCEL` là
  terminal và được echo lại để bên gửi không reconnect nhầm.
- M4: CLI in `session_id` sau mỗi phiên và nhận `--resume <32-hex>`.
- M4: integration test loopback ngắt kết nối dữ liệu giữa phiên (1 lần và 3 lần
  ở các mốc khác nhau), pause/resume và cancel; kiểm tra digest, nội dung file
  và lượng byte gửi lại.
- M4: từ chối dứt điểm thay vì treo khi bên nhận từ chối; lỗi frame ERROR không
  bị nhầm thành lỗi mạng có thể thử lại.
- M5: protocol v5 với frame `PAIRING = 0x0E`, `PAIR_REQUEST`/`PAIR_RESPONSE`/
  `PAIR_CONFIRM`, capability `QR pairing` (`0x0010`) và `pairing` (`0x0020`).
- M5: discovery song song mDNS `_sparkdrop._tcp.local.` và UDP multicast
  `239.255.42.42:47201`; gói announce nhị phân `MGD1`, announce 2 s/10 s rồi 30 s,
  hết hạn sau 90 s, hợp nhất theo `device_id`.
- M5: ghép đôi PIN 6 số hoặc QR `sparkdrop://pair?host=&port=&fp=&token=`; mutual
  TLS, token 32 byte dùng một lần, SAS 6 số suy ra từ hai fingerprint.
- M5: kho tin cậy SQLite (`trusted_devices`, `settings`, `transfers`) với
  `Unknown`/`Trusted`/`Changed`; fingerprint đổi bị chặn trước PIN; `auto_accept`
  và `mark_seen` cho thiết bị đã tin cậy.
- M5: CLI `discover`, `pair` (listen/QR/PIN/IP thủ công) và `trusted
  list|remove|auto`; identity và trust DB tự tạo cạnh nhau.
- M5: integration test ghép đôi loopback (PIN đúng, token QR, PIN sai, fingerprint
  đổi, thiết bị đã tin cậy bỏ qua SAS, cert pin sai) và test UDP discovery.
- M6: `sparkdrop-node` gom runtime (identity, trust, discovery, pairing, nhận/gửi,
  lịch sử) sau một API lệnh JSON + snapshot; `sparkdrop-bridge` cdylib expose
  `sd_call`/`sd_version`/`sd_pick_paths`/`sd_open_path` qua `flutter_rust_bridge`.
- M6: app Flutter nối dữ liệu thật cho trang chủ, thiết bị/tin cậy, ghép đôi,
  truyền, lịch sử, cài đặt và chẩn đoán; poll snapshot 600 ms, i18n vi/en.
- M6: chọn file/thư mục và mở đường dẫn bằng Rust (`rfd`); tray + balloon
  notification native trên Windows, `osascript`/`notify-send` ở nền tảng khác.
- M6: kéo-thả file/thư mục vào cửa sổ Windows (`WM_DROPFILES`) mở thẳng màn hình
  gửi với các path đã chọn; cài đặt cổng lắng nghe được lưu và áp dụng sau khi
  khởi động lại.
- M6: sự kiện `file_event {file_id, path, status}` theo từng file; UI hiển thị
  danh sách file pending/completed/skipped trong thẻ truyền.
- M6: lưu `source_paths` (schema v2) và nút "Tiếp tục" trong lịch sử để resume
  thủ công sau khi khởi động lại (một path; cần thiết bị kia trực tuyến).
- M6: chẩn đoán đo thông lượng thật qua kết nối mutual TLS (`PROBE`/`PROBE_ACK`,
  mặc định 32 MiB), hiển thị interface/port/warning và xuất snapshot chẩn đoán.
- M7: Android shell gồm `MainActivity` + `TransferService`: foreground service
  `dataSync` giữ tiến trình khi tắt màn hình (kèm partial wake lock), notification
  tiến trình gửi/nhận, `MulticastLock` cho discovery và xin quyền thông báo
  Android 13+.
- M7: Gradle task `cargoNdk` build `sparkdrop-bridge` cho `arm64-v8a`/`x86_64`
  bằng `cargo ndk`; bridge chỉ phụ thuộc `rfd` trên desktop.
- M7: đường dẫn dữ liệu Android (`filesDir`, external files Downloads) được
  truyền vào lệnh `start`; node không còn phụ thuộc biến môi trường desktop.
- M7: chọn file/thư mục qua SAF, sao vào cache rồi gửi; mở file nhận qua
  `FileProvider`; màn hình chọn đường dẫn tự chuyển sang picker Android.
- M7: nút “Lưu vào Downloads” trong lịch sử; API 29+ ghi qua `MediaStore` với
  `IS_PENDING`, API ≤ 28 dùng thư mục Downloads công khai.
- M9: harness soak/công suất `tests/soak.rs` (thời gian, kích thước, số luồng,
  ngưỡng RSS cấu hình qua biến môi trường) và bản chạy ngắn trong `cargo test`.
- M9: property test cho `Frame`/`FrameHeader`, batch, control message,
  announcement, pairing ticket, fingerprint và địa chỉ peer.
- M9: fuzz target `frame`, `control`, `batch`, `discovery`, `pairing` cho
  `cargo-fuzz` + workflow Linux hằng tuần.
- M9: `docs/security-review.md` đối chiếu mục 8 của kế hoạch.
- M9: giới hạn tần suất kết nối điều khiển theo địa chỉ IP (`ConnectionLimiter`:
  burst 8, sau đó 1 kết nối/2 s, tối đa 256 địa chỉ được theo dõi).
- Integration test loopback: truyền file nhiều chunk trên 4 luồng, file rỗng,
  cây thư mục có mtime, 300 file nhỏ nhiều trang manifest, ba chính sách trùng
  tên, sai fingerprint, vượt hạn mức.
- `sparkdrop nettest` đo băng thông TCP thô client/server.
- App Flutter: design tokens, theme sáng/tối, shell responsive, logo động, các màn hình đầy đủ.
- Đổi tên toàn dự án Meshgate → SparkDrop: crate `sparkdrop-*`, CLI `sparkdrop`, QR
  `sparkdrop://`, mDNS `_sparkdrop._tcp.local.`, app id `app.sparkdrop.sparkdrop`,
  binary `sparkdrop.exe`, thư mục dữ liệu và toàn bộ UI/tài liệu.
- Bộ nhận diện mới: mark quả cầu cam `#FF6A1A` với sao bốn cánh, icon cho
  Windows/macOS/iOS/Android, animation loop và bảng màu cam thay cho indigo/teal.
- Tài liệu: UI/UX plan, brand, protocol draft, architecture, benchmarks.
- CI: Rust (fmt/clippy/test trên 3 HĐH), Flutter (analyze/test/build Windows).
- Script thiết lập môi trường Windows/macOS.

### Changed

- Giao diện Flutter v2: bề mặt phẳng, viền 1 px, bỏ toàn bộ gradient; theme tối
  dùng màu hành động chính là trắng thay vì cam. Trang chủ bỏ hero radar, lưới
  thiết bị chuyển sang `Wrap` 1/2/3 cột; Send, Transfers, History, Devices,
  Settings và Diagnostics dùng khung trang responsive chung, không còn tràn
  ngang ở cửa sổ hẹp.
- Logo trong app được vẽ lại bằng `CustomPainter` từ hình học SVG, giữ sắc nét
  ở 16–48 px, có animation pulse/ring và tôn trọng giảm chuyển động. Theme tối
  hiển thị mark màu trắng.
- Ghi file nhỏ: batch đi qua pool 8 luồng cố định thay vì mỗi kết nối dữ liệu
  tự mở 8 luồng riêng (trước đây 8 batch đồng thời = 64 luồng trên cùng thư
  mục). Thư mục cha được tạo một lần cho mỗi batch; journal ghi cả batch trong
  một lần lấy khóa.
- `TransferView` chỉ giữ 256 mục file gần nhất. Trước đây mỗi file phải quét
  tuyến tính danh sách (bậc hai với phiên nhiều file) và toàn bộ danh sách được
  tuần tự hóa lại sau mỗi lần poll.
- B3 (100.000 × 4 KB) đo được 940 file/s trên máy Windows hiện tại; trần tạo
  file thô cùng máy là 1.210 file/s nên KPI 3.000 file/s phụ thuộc phần cứng/
  cấu hình quét trực tuyến, không phải mã pipeline.

### Fixed

- `parse_fingerprint` panic khi chuỗi 64 byte chứa ký tự UTF-8 nhiều byte (QR
  link hoặc tham số dòng lệnh bị sửa); giờ trả `InvalidFingerprint`.
- Nhận file: TLS handshake và frame `HELLO` đầu tiên có timeout 10 s, kết nối
  treo không còn chặn các thiết bị khác.
- Nhận file: chờ `OFFER` quá 30 s thì ngắt kết nối và quay lại vòng `accept`.
- Identity rỗng (ghi lần đầu bị gián đoạn, ví dụ tiến trình bị hệ điều hành
  dừng) được tạo lại thay vì chặn khởi động; file hỏng khác vẫn bị từ chối để
  không âm thầm đổi fingerprint.

### Notes

- iOS (M8) và build macOS tạm hoãn vì chưa có Mac/iPhone để build và kiểm thử;
  mã desktop dùng chung vẫn được giữ để tiếp tục khi có phần cứng.
- M6: UI desktop đã dùng dữ liệu thật và engine Rust; các plugin Flutter
  (file_selector/tray_manager/local_notifier) chưa dùng được khi Windows chưa bật
  Developer Mode nên chức năng tương ứng được làm native/Rust.
