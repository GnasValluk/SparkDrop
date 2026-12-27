# Android

M7 đưa lõi Rust và ứng dụng Flutter lên Android. Tài liệu này ghi lại cách
build, các thành phần chỉ có trên Android và những giới hạn còn lại.

## Build

Yêu cầu:

- Android SDK: platform 36, build-tools 36, NDK `28.2.13676358`.
- Rust targets: `armv7-linux-androideabi`, `aarch64-linux-android`,
  `x86_64-linux-android`.
- `cargo-ndk` 4.x (`cargo install cargo-ndk --locked`).

```bash
rustup target add armv7-linux-androideabi aarch64-linux-android x86_64-linux-android
cargo install cargo-ndk --locked

cd app
flutter build apk --debug
```

Gradle chạy task `cargoNdk` trước `merge*JniLibFolders`, biên dịch
`sparkdrop-bridge` cho `armeabi-v7a`, `arm64-v8a` và `x86_64`, rồi đặt
`libsparkdrop_bridge.so` vào `app/src/main/jniLibs/`. Thư mục `jniLibs` là đầu ra
build và không được commit.

Có thể gọi riêng:

```bash
cd core
cargo ndk -t armeabi-v7a -t arm64-v8a -t x86_64 \
  -o ../app/android/app/src/main/jniLibs \
  build -p sparkdrop-bridge --release
```

Nếu `cargo ndk` báo thiếu NDK, đặt `ANDROID_NDK_HOME` trỏ tới
`$ANDROID_HOME/ndk/28.2.13676358`.

## Thành phần Android

| Thành phần | Vai trò |
|---|---|
| `MainActivity.kt` | Kênh `sparkdrop/platform`: đường dẫn ứng dụng, hình dạng màn hình (`isScreenRound`), multicast lock, SAF picker, mở file, điều khiển foreground service, link info, Wi-Fi Direct |
| `NetworkBridge.kt` | Đọc loại link/SSID/băng tần/kênh/tốc độ adapter từ `ConnectivityManager` + `WifiManager`; mở panel cài đặt mạng |
| `WifiDirectBridge.kt` | `WifiP2pManager`: tạo/tham gia/rời nhóm, nhận `groupOwnerAddress` cho QR |
| `TransferService.kt` | Foreground service `dataSync` giữ tiến trình sống khi tắt màn hình; notification tiến trình |
| `mobile_scanner` | Quét QR ghép đôi bằng camera; cần quyền `CAMERA`, khai báo camera là không bắt buộc |
| `jniLibs/libsparkdrop_bridge.so` | Cầu nối FRB do Gradle build |
| Rust `sparkdrop-node` | Runtime, discovery, pairing, truyền file (không đổi so với desktop) |

### Link info và Wi-Fi Direct

- `networkLinks` trả `kind`, `interface`, `address`, `prefix_len`, `link_mbps`,
  `ssid`, `band_ghz`, `channel`. Dart chỉ coi đây là metadata hiển thị; Rust vẫn
  là nguồn quyết định interface/route.
- Quyền: `ACCESS_WIFI_STATE`, `CHANGE_WIFI_STATE`, `NEARBY_WIFI_DEVICES`
  (`neverForLocation`, API 33+) và `ACCESS_FINE_LOCATION`/`ACCESS_COARSE_LOCATION`
  (tối đa API 32). Ứng dụng không tự bật Wi-Fi/hotspot/USB tethering; chỉ mở
  `Settings.ACTION_WIFI_SETTINGS`, `android.settings.TETHER_SETTINGS` hoặc
  `Settings.ACTION_WIRELESS_SETTINGS`.
- Wi-Fi Direct chỉ Android ↔ Android: `createGroup` hoặc `connect` với WPS PBC.
  Sau khi nhóm lên, owner phát QR `kind=wifi_direct` dùng IP `p2p0`. Multicast
  trên `p2p0` có thể bị chặn nên QR/IP thủ công là đường chính.
- Nhóm Wi-Fi Direct **không** phải trust: vẫn TLS 1.3 mutual + fingerprint và
  SAS khi ghép mới. `removeGroup` được gọi khi rời nhóm hoặc activity bị huỷ.

### Đồng hồ / Wear OS

- `AndroidManifest.xml` khai báo `android.hardware.type.watch` là tính năng không
  bắt buộc để cùng một APK cài được trên đồng hồ mà không loại thiết bị thường.
- Khi khung có cạnh ngắn ≤ 300 px hoặc tỉ lệ đặc biệt (xem
  `docs/ui-ux-plan.md` §7.1), ứng dụng tự chuyển sang `WatchShell` ba trang
  vuốt; không cần bản build riêng cho Wear OS.
- `MainActivity` trả `isScreenRound` từ `resources.configuration.isScreenRound`
  để `WatchShell` thụt nội dung khỏi viền tròn. Màn hình thường trả `false`.
- Giao diện đồng hồ đã được kiểm thử bằng widget test ở 200×200, 200×400 và
  400×200; chưa kiểm thử trên đồng hồ thật hoặc emulator Wear OS.

### Đường dẫn dữ liệu

Rust không dựa vào biến môi trường trên Android. Dart lấy từ `MainActivity`:

- `dataDir`: `filesDir` — identity, SQLite, log (`filesDir/logs/sparkdrop.log`,
  xoay vòng khi quá 4 MiB; **Xuất log** trong Cài đặt gom log này vào file JSON
  để gửi kèm báo lỗi). Trên Android, file JSON vừa tạo còn được sao ra thư mục
  nhận đã chọn hoặc `Download/SparkDrop` công khai qua cùng đường xuất bản có
  cấu trúc; ứng dụng chỉ báo thành công kèm đường dẫn thư mục hiển thị sau khi
  bản sao thực sự ghi xong, còn lỗi quyền/ghi được báo rõ trong thông báo.
- `receiveDir`: thư mục Rust ghi tệp nhận. Trên Android 7–9 (API ≤ 28) khi đã có
  `WRITE_EXTERNAL_STORAGE`, đây là đích hiển thị trực tiếp: thư mục SAF đã chọn
  nếu ánh xạ được sang filesystem, hoặc `Download/SparkDrop` khi chưa chọn hay
  grant đã mất. Ở API khác hoặc khi chưa có quyền, đây là vùng đệm riêng
  `getExternalFilesDir(DIRECTORY_DOWNLOADS)/SparkDrop`; phiên nhận xong được tự
  động sao sang thư mục đích người dùng chọn (mặc định `Download/SparkDrop`) để
  trình quản lý tệp nào cũng thấy, rồi bản sao tạm đã xác minh được xoá.
- `stagingDir`: vùng đệm riêng `getExternalFilesDir(DIRECTORY_DOWNLOADS)/SparkDrop`.
  Dart chỉ đưa các nguồn nằm trong thư mục này vào hàng chờ xuất bản, nên phiên
  nhận trực tiếp vào thư mục hiển thị không bị sao thêm lần nữa.
- `cacheDir`: bản sao tạm của file chọn qua SAF trước khi gửi (chỉ dùng khi
  không lấy được đường dẫn filesystem trực tiếp).

Các đường dẫn này được truyền trong lệnh `start` (`identity`, `store`,
`receive_dir`, `name`). Trên Android, mỗi lần khởi động đều truyền thêm
`force_receive_dir: true` để Rust dùng đúng `receiveDir` mà shell đang truy cập
được, thay vì giá trị cũ trong SQLite; sau khi cấp quyền hoặc đổi thư mục, Dart
gọi `settings_set` để cập nhật `receive_dir` trực tiếp cho phiên nhận kế tiếp.

### Lần chạy đầu, đặt lại và gỡ cài đặt

- `SharedPreferences("sparkdrop")` giữ trạng thái onboarding, ngôn ngữ và chủ đề;
  reset xoá cả tệp này.
- **Đặt lại ứng dụng:** dừng node và foreground service, xoá `filesDir`,
  `cacheDir`, `noBackupFilesDir`, `shared_prefs` cùng thư mục ngoài của ứng dụng,
  rồi khởi động lại activity. Ứng dụng mở ở `/welcome`.
- **Gỡ cài đặt ứng dụng:** mở hộp thoại gỡ cài đặt hệ thống qua `ACTION_DELETE`.
  Tệp người dùng đã lưu vào Downloads công khai không bị xoá.

### Thư mục nhận

Người dùng chọn thư mục đích ngay ở màn hình chào mừng (Android) hoặc trong
Cài đặt. `MainActivity` mở `ACTION_OPEN_DOCUMENT_TREE`, giữ quyền ghi lâu dài
bằng `takePersistableUriPermission` và lưu URI trong
`SharedPreferences("sparkdrop")` (`receive_tree`, `receive_folder_name`).

- Trên Android 7–9 (API ≤ 28) khi đã có `WRITE_EXTERNAL_STORAGE` và đích là
  thư mục mặc định `Download/SparkDrop` hoặc cây SAF ánh xạ được sang filesystem,
  Rust ghi thẳng vào đích hiển thị (`receiveDir`) và bỏ qua bước xuất bản, nên
  mỗi tệp chỉ được ghi một lần. Nếu thư mục ánh xạ không tạo/ghi được, shell lùi
  về vùng đệm riêng để phiên nhận không thất bại hàng loạt.
- Ở API 29+ hoặc khi chưa có quyền lưu trữ (và với cây SAF của provider khác
  không ánh xạ được), Rust ghi vào vùng đệm riêng để không phụ thuộc quyền bộ
  nhớ và không làm hỏng bản ghi khi ứng dụng bị kill.
- Khi phiên nhận hoàn tất từ vùng đệm, Dart gọi `publishReceived`; `MainActivity`
  sao nội dung vào cây SAF đã chọn qua `DocumentsContract` (không cần đường dẫn
  filesystem), hoặc vào `Download/SparkDrop` công khai khi người dùng chưa chọn
  hay grant SAF đã hết hiệu lực. Nguồn nằm ngoài `stagingDir` (nhận trực tiếp)
  không được đưa vào hàng chờ xuất bản.
- Với cây SAF của nhà cung cấp bộ nhớ ngoài
  (`com.android.externalstorage.documents`, ví dụ `primary:Download/SparkDrop`)
  hoặc document id dạng `raw:/...` mà grant lâu dài bị mất trên Android 7,
  `MainActivity` ánh xạ tree URI về thư mục filesystem tương ứng (có kiểm tra
  đường dẫn chuẩn nằm trong gốc volume) và vẫn ghi đúng thư mục người dùng đã
  chọn khi có quyền lưu trữ (hoặc dùng grant SAF nếu provider còn hỗ trợ). Nhờ
  vậy lựa chọn thư mục không bị xoá oan và không âm thầm quay về bộ nhớ ứng dụng.
- Kết quả trả về có cấu trúc: `saved`, `failed`, `error`, `permissionDenied`,
  `warning`, `published` và `target`; Dart chỉ đánh dấu phiên đã xuất bản khi
  không còn đường dẫn lỗi. `published` là danh sách ánh xạ từng root nguồn sang
  đích hiển thị (kèm `name`, `size`, `modified_at`, `dir`, `external`), còn
  `target` là thư mục/URI đích chung.
- Sau khi xuất bản, Dart gọi lệnh Rust `receive_relocate` để cập nhật
  `save_path`/`items` của phiên trong SQLite sang đích hiển thị. Chỉ khi Rust
  trả về các `source` đã khớp thì Dart mới gọi `cleanupPublished`; shell chỉ xoá
  root nằm thực sự trong vùng đệm `receiveDir` và đã được ghi vào
  `verifiedPublishes` của tiến trình hiện tại khi sao thành công. Root lỗi hoặc
  một phần chưa sao được giữ nguyên để thử lại; không đụng tới tệp người dùng
  chọn hay log nội bộ đã xuất. Nhờ vậy không còn bản sao trùng trong
  `Android/data/.../SparkDrop` sau khi tệp đã nằm ở thư mục đích.
- Đích SAF/MediaStore/đường dẫn `Download/...` tương đối được đánh dấu
  `external` để Rust không báo nhầm là thiếu sau khi bản tạm bị xoá; đích
  filesystem được stat lại theo đường dẫn đã chuyển. Hàng đợi
  `pending_receives` và danh sách `published_receives` được lưu trong
  `SharedPreferences`, tự thử lại theo backoff (30 s khi bị từ chối quyền) kể
  cả sau khởi động lại, và chỉ gửi lại các root còn thiếu khi một phần đã
  thành công. Khi khởi động, lịch sử cũng được quét để đưa lại các phiên nhận
  đã xong nhưng mục vẫn nằm trong vùng đệm (trường hợp tiến trình bị dừng giữa
  lúc Rust ghi hoàn tất và Dart kịp lưu `pending_receives`); hàng cũ không có
  `items` được bỏ qua để không sao lặp lịch sử trước 0.5.5. Chỉ root của phiên
  vừa xong được sao (đường dẫn một root không bị ghép lặp thành `<root>/<root>`),
  nên phiên cũ trong vùng đệm không bị nhân bản. Khi chọn thư mục mới trong
  onboarding/Cài đặt, hàng đợi được thử lại ngay.
- Trên Android 7–9 (API ≤ 28), quyền `WRITE_EXTERNAL_STORAGE` được hỏi sớm lúc
  khởi động kể cả khi đã chọn cây SAF, vì đường ánh xạ filesystem và đường nhận
  trực tiếp cần quyền này để không mất grant SAF tạm sau khi khởi động lại. Kết
  quả trả về sau khi người dùng trả lời hộp thoại; Dart đọc lại `paths()` và cập
  nhật `receive_dir` của node đang chạy. Chọn thư mục thủ công hoặc thử lại xuất
  bản sẽ xin lại quyền (`force: true`) nếu trước đó đã từ chối. Từ chối quyền
  vẫn không làm mất tệp khi provider còn grant SAF ghi được.
- Grant SAF đã lưu nhưng không còn hiệu lực và không ánh xạ được sang thư mục
  filesystem sẽ bị xoá khỏi pref; lần xuất bản đó ghi vào `Download/SparkDrop`
  kèm cảnh báo `folder_permission_lost` và nhãn thư mục được đồng bộ lại theo
  đích thực tế. Nhánh ghi `file://` của một số picker Android 7 cũng được hỗ
  trợ. Mọi lời gọi kênh còn chờ (picker, hàng đợi quyền, tác vụ xuất bản nền)
  được hoàn tất với lỗi có cấu trúc khi Activity bị huỷ, nên Future phía Dart
  không bị treo.
- Khi không thể sao tệp ra thư mục hiển thị (quyền lưu trữ bị từ chối, grant
  thư mục mất và không ánh xạ được, hoặc lỗi ghi), Dart lưu `pendingPublishCount`
  và `publishError` vào trạng thái node: màn hình chính hiện banner cảnh báo kèm
  nút **Chọn thư mục**, đồng thời phát thông báo trong ứng dụng. Hàng đợi vẫn
  tiếp tục thử lại theo backoff nên không còn thất bại im lặng.
- Quyền ghi cây SAF được giữ lâu dài bằng `takePersistableUriPermission`; ứng
  dụng thử cờ đọc + ghi đầy đủ trước, kể cả khi picker Android 7 chỉ trả cờ
  quyền thiếu, rồi mới lùi về cờ picker đã cấp. Provider không hỗ trợ quyền lâu
  dài vẫn dùng được grant tạm trong phiên hiện tại; URI con do `createDocument`
  trả về được chuẩn hoá lại dạng tree để ghi được thư mục lồng nhau.
- Máy không có `DocumentsUI` (một số Wear OS / Android 7 tuỳ biến) báo
  `unavailable` thay vì crash; ứng dụng hiện thông báo và giữ thư mục mặc định.
  Người dùng bấm huỷ picker thì không hiện thông báo này.
- Nhãn thư mục hiển thị trong onboarding, Cài đặt, màn hình chính và chẩn đoán;
  nút chọn lại dùng cùng picker. Màn hình Media, Lịch sử và Thẻ truyền đã xong
  mở thẳng tệp/thư mục đích hiển thị (đường dẫn filesystem, URI SAF hoặc
  `content://` MediaStore) thay vì mở thư mục tạm trong `Android/data`; nếu
  không mở được mới quay về thư mục nhận đã chọn.

### Chọn và mở file

Android không trả đường dẫn filesystem từ SAF. `MainActivity` mở
`ACTION_OPEN_DOCUMENT` (hoặc `ACTION_OPEN_DOCUMENT_TREE` cho thư mục) và trả
đường dẫn cho Rust:

- Trên Android 7–9 (API ≤ 28) khi đã có quyền đọc bộ nhớ, URI của provider bộ
  nhớ ngoài (`com.android.externalstorage.documents`), URI `file://` và document
  id `raw:/...` được ánh xạ thẳng sang đường dẫn filesystem. Rust đọc tệp gốc để
  gửi, không sao chép toàn bộ nội dung vào `cacheDir/picked/` trước.
- Provider khác (cloud, MediaStore không có `raw:`, v.v.) hoặc khi chưa có quyền
  vẫn sao nội dung vào `cacheDir/picked/` rồi trả đường dẫn cho Rust. Cách này
  giữ API gửi theo path hiện tại và không cần quyền bộ nhớ; đổi lại file lớn bị
  sao chép một lần trước khi gửi. Quyền `READ_EXTERNAL_STORAGE` được khai báo
  với `maxSdkVersion="28"`.

File nhận được mở qua `FileProvider` (`${applicationId}.fileprovider`) với
đường dẫn filesystem, hoặc qua `content://` với đích SAF/MediaStore đã lưu. Nếu
không có ứng dụng phù hợp, app hiện thông báo thay vì crash; màn hình Media và
Lịch sử quay về thư mục nhận đã chọn trên Android.

### Lưu vào Downloads

Với phiên nhận qua vùng đệm riêng (API 29+ hoặc chưa có quyền lưu trữ), sau khi
nhận xong ứng dụng tự sao tệp sang thư mục đích (mục “Thư mục nhận”); phiên nhận
trực tiếp trên Android 7–9 đã nằm sẵn ở đích nên bỏ qua bước này. Màn hình lịch
sử giữ thêm nút “Lưu vào Downloads” làm dự phòng, và bấm vào một dòng nhận đã
xong sẽ mở thư mục nhận hiển thị (không mở thư mục tạm):

- Thư mục SAF đã chọn: `publishToTree` tạo document qua `DocumentsContract`, tự
  đổi tên khi trùng.
- Không có cây SAF: API 29+ ghi qua `MediaStore.Downloads` vào
  `Download/SparkDrop/…`, đặt `IS_PENDING=1` trong lúc ghi rồi `0` khi xong.
  Không cần quyền bộ nhớ.
- API ≤ 28: ghi trực tiếp vào `Environment.DIRECTORY_DOWNLOADS/SparkDrop` với
  quyền `WRITE_EXTERNAL_STORAGE` khai `maxSdkVersion="28"`; nếu quyền chưa có,
  ứng dụng xin một lần rồi mới sao. Nhánh này chỉ chạy khi không có cây SAF
  đang dùng được.
- Thư mục được duyệt đệ quy; tên trùng được đổi hậu tố, bản cũ không bị ghi đè.
  Nếu một lần sao chép lỗi giữa đường, các URI/tệp vừa tạo trong lần đó được
  xoá lại trước khi báo đường dẫn lỗi để lần thử sau không nhân bản; với cây
  SAF, shell duyệt và xoá cả cây con của thư mục vừa tạo dở.
- Thư mục rỗng trên API 29+: `MediaStore` không có dòng cho thư mục nên shell
  thử tạo trực tiếp dưới `Download/SparkDrop`; nếu provider chặn, lỗi được báo
  thật và phiên vẫn nằm trong hàng đợi thử lại, không bị tính là đã xuất bản.
- Nút “Lưu vào Downloads” thủ công trong lịch sử sao các mục filesystem của
  phiên (từ `items` do `history` trả về), bỏ qua đích `external`/content URI vì
  tệp đã nằm sẵn ở thư mục người dùng chọn; khi không còn mục nào sao được thì
  nút bị ẩn. Đường tự động sau khi nhận mới là đường chính xác theo từng root.

### Nền và tiết kiệm pin

- `MulticastLock` được giữ khi node chạy để mDNS/UDP multicast hoạt động.
- Foreground service được bật ngay sau khi node khởi động; service giữ
  `PARTIAL_WAKE_LOCK` và notification cập nhật tiến trình đang gửi/nhận (tối đa
  2 giây một lần).
- Android 13+ xin `POST_NOTIFICATIONS` khi khởi động lần đầu.

### Thông báo

`TransferService` sở hữu bốn kênh:

| Kênh | Mức | Dùng cho |
|---|---|---|
| `sparkdrop_offers` | HIGH | Lời mời nhận file, có rung |
| `sparkdrop_pairing` | HIGH | Yêu cầu xác nhận mã ghép đôi (SAS) |
| `sparkdrop_results` | DEFAULT | Bắt đầu truyền, hoàn tất, thất bại, ghép đôi |
| `sparkdrop_transfers` | LOW | Tiến trình nền của foreground service |

- Dart gọi `sparkdrop/platform.notify` với `title`, `body`, `type`, `route` và
  `id`; `type` chọn kênh/ưu tiên, `route` (`/transfers`, `/devices`, …) được gắn
  vào intent để bấm thông báo mở đúng màn hình.
- `id` là khóa phiên do Dart gửi xuống, nên hai lời mời hoặc hai phiên cùng tên
  không ghi đè nhau; thông báo tiến trình vẫn dùng id cố định.
- `clearEvents` chỉ hủy các id sự kiện đã phát, không đụng notification tiến
  trình của foreground service.
- Khi app đang mở, `NotificationService` mặc định không đẩy thông báo ngoài app
  nếu bật "Chỉ khi chạy nền"; thông báo trong app vẫn hoạt động độc lập.
- Android 13+ không có quyền thông báo: service vẫn chạy, chỉ bỏ qua thông báo.

## Giới hạn hiện tại

- Chưa truyền file descriptor trực tiếp; SAF của provider không ánh xạ được
  filesystem vẫn được xử lý bằng cách sao vào cache. Android 7–9 dùng trực tiếp
  đường dẫn filesystem cho URI bộ nhớ ngoài/`file://`/`raw:/...` khi có quyền đọc.
- "Lưu vào Downloads" thủ công vẫn sao chép thêm một bản vào thư mục
  Downloads công khai. Với đường tự động sau khi nhận qua vùng đệm, bản tạm đã
  xác minh trong `stagingDir` được xoá sau khi lịch sử/media được chuyển sang
  đích; nếu sao hoặc chuyển đường dẫn thất bại, bản tạm được giữ lại để thử lại.
  Phiên nhận trực tiếp trên Android 7–9 không đi qua hàng chờ xuất bản. Đích
  SAF/MediaStore được đánh dấu `external` nên không được Rust kiểm tra lại trên
  đĩa; nếu người dùng xoá hoặc đổi tệp ở đích đó, ứng dụng không phát hiện được.
- Chưa có kiểm thử thiết bị/emulator cho luồng nhận trực tiếp, xuất bản rồi dọn
  bản tạm của 0.5.6; mới kiểm chứng bằng unit/widget test, build APK debug và
  build Windows.
- Chưa tinh chỉnh tham số mobile theo số đo; `MAX_STREAMS_MOBILE = 4`,
  `MOBILE_CHUNK = 2 MiB` mới là giá trị mặc định từ lý thuyết.
- Chưa đo pin/khóa màn hình trên thiết bị thật; cần kiểm thử trên vài hãng máy.
- iOS/M8 tạm hoãn vì chưa có Mac/iPhone; khi có phần cứng sẽ dùng xcframework
  và URL có phạm vi bảo mật.

## Kiểm thử

```bash
cd app
flutter build apk --debug
adb install -r build/app/outputs/flutter-apk/app-debug.apk
adb shell am start -n app.sparkdrop.sparkdrop/.MainActivity
adb logcat -s flutter:* AndroidRuntime:E
```

Kịch bản tối thiểu:

1. Mở app, cấp quyền thông báo, xác nhận notification foreground xuất hiện.
2. Ghép đôi với máy Windows trong cùng mạng.
3. Gửi một file từ Windows sang Android; kiểm tra file xuất hiện trong
   `Download/SparkDrop` của trình quản lý tệp, mở được từ lịch sử, và bản sao
   tạm trong `Android/data/app.sparkdrop.sparkdrop/files/Download/SparkDrop`
   đã bị xoá.
4. Chọn thư mục đích ở màn hình chào mừng hoặc Cài đặt; nhận thêm một file và
   xác nhận file rơi đúng thư mục đã chọn (kể cả sau khi khởi động lại ứng dụng
   trên Android 7). Trên máy không có `DocumentsUI`, app phải hiện thông báo và
   giữ mặc định `Download/SparkDrop` thay vì dừng.
5. Từ chối quyền lưu trữ trên Android 7 khi chưa chọn thư mục, nhận một file:
   màn hình chính phải hiện banner cảnh báo kèm nút **Chọn thư mục**; sau khi
   chọn thư mục, tệp phải được chuyển ra đó và banner biến mất.
6. Bấm **Xuất log** trong Cài đặt/chẩn đoán: thông báo thành công chỉ hiện sau
   khi file JSON xuất hiện trong thư mục nhận hoặc `Download/SparkDrop` thật.
7. Gửi một file từ Android sang Windows qua SAF picker.
8. Tắt màn hình khi đang nhận file lớn; phiên phải tiếp tục.
