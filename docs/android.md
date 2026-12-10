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
| `MainActivity.kt` | Kênh `sparkdrop/platform`: đường dẫn ứng dụng, multicast lock, SAF picker, mở file, điều khiển foreground service, link info, Wi-Fi Direct |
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

### Đường dẫn dữ liệu

Rust không dựa vào biến môi trường trên Android. Dart lấy từ `MainActivity`:

- `dataDir`: `filesDir` — identity, SQLite, log (`filesDir/logs/sparkdrop.log`,
  xoay vòng khi quá 4 MiB; **Xuất log** trong Cài đặt gom log này vào file JSON
  để gửi kèm báo lỗi).
- `receiveDir`: `getExternalFilesDir(DIRECTORY_DOWNLOADS)/SparkDrop` — nơi nhận
  file, không cần quyền bộ nhớ.
- `cacheDir`: bản sao tạm của file chọn qua SAF trước khi gửi.

Các đường dẫn này được truyền trong lệnh `start` (`identity`, `store`,
`receive_dir`, `name`).

### Lần chạy đầu, đặt lại và gỡ cài đặt

- `SharedPreferences("sparkdrop")` giữ trạng thái onboarding, ngôn ngữ và chủ đề;
  reset xoá cả tệp này.
- **Đặt lại ứng dụng:** dừng node và foreground service, xoá `filesDir`,
  `cacheDir`, `noBackupFilesDir`, `shared_prefs` cùng thư mục ngoài của ứng dụng,
  rồi khởi động lại activity. Ứng dụng mở ở `/welcome`.
- **Gỡ cài đặt ứng dụng:** mở hộp thoại gỡ cài đặt hệ thống qua `ACTION_DELETE`.
  Tệp người dùng đã lưu vào Downloads công khai không bị xoá.

### Chọn và mở file

Android không trả đường dẫn filesystem từ SAF. `MainActivity` mở
`ACTION_OPEN_DOCUMENT` (hoặc `ACTION_OPEN_DOCUMENT_TREE` cho thư mục), sao nội
dung vào `cacheDir/picked/`, rồi trả đường dẫn cho Rust. Cách này giữ API gửi
theo path hiện tại và không cần quyền bộ nhớ; đổi lại file lớn bị sao chép một
lần trước khi gửi.

File nhận được mở qua `FileProvider` (`${applicationId}.fileprovider`). Nếu
không có ứng dụng phù hợp, app hiện toast thay vì crash.

### Lưu vào Downloads

File nhận nằm trong bộ nhớ riêng của ứng dụng. Màn hình lịch sử có nút “Lưu vào
Downloads” cho mỗi phiên nhận đã xong:

- API 29+: `MainActivity.saveToDownloads` ghi từng file qua
  `MediaStore.Downloads` vào `Download/SparkDrop/<tên phiên>/…`, đặt
  `IS_PENDING=1` trong lúc ghi rồi `0` khi xong. Không cần quyền bộ nhớ.
- API ≤ 28: ghi trực tiếp vào `Environment.DIRECTORY_DOWNLOADS/SparkDrop` với
  quyền `WRITE_EXTERNAL_STORAGE` khai `maxSdkVersion="28"`.
- Thư mục được duyệt đệ quy; tên trùng do MediaStore tự đổi, bản cũ không bị ghi
  đè.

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

- Chưa truyền file descriptor trực tiếp; SAF được xử lý bằng cách sao vào cache.
- “Lưu vào Downloads” sao chép thêm một lần; file gốc vẫn nằm trong bộ nhớ riêng
  của ứng dụng cho tới khi người dùng xóa.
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
3. Gửi một file từ Windows sang Android; mở file từ màn hình lịch sử.
4. Gửi một file từ Android sang Windows qua SAF picker.
5. Tắt màn hình khi đang nhận file lớn; phiên phải tiếp tục.
