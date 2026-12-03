# Rà soát bảo mật – M9

Ngày: 2026-12-03
Phạm vi: `core/` (Rust) và phần Android shell của `app/`
Đối chiếu: kế hoạch sản phẩm (mục 8.1, 8.2 và 9.1)

Tài liệu này là kết quả rà soát mã nguồn, không phải chứng nhận độc lập. Mỗi
mục ghi rõ nơi cài đặt, cách đã kiểm chứng và phần còn thiếu.

## 1. Đối chiếu mô hình đe dọa (mục 8.1)

| Mối đe dọa | Biện pháp trong mã | Trạng thái |
|---|---|---|
| Nghe lén | Chỉ TLS 1.3, không có fallback | ✅ `tls.rs` |
| Giả mạo thiết bị (MITM) | Mutual TLS + ghim fingerprint + SAS khi ghép đôi | ✅ `tls.rs`, `pairing.rs` |
| Thiết bị giả tên | Announcement mang fingerprint; UI hiện fingerprint/SAS; trust store phân biệt mới/đã biết | ✅ `discovery.rs`, `store` |
| Ghi file ra ngoài thư mục nhận | `validate_rel_path` + `safe_join` + chặn symlink ở thư mục cha | ✅ `paths.rs`, `session.rs` |
| Làm đầy đĩa / manifest khổng lồ | Hạn mức item/byte mỗi phiên, kiểm tra dung lượng trống trước khi nhận | ✅ `session.rs` |
| Từ chối dịch vụ | Giới hạn frame/batch/packet, timeout handshake và ACK | ⚠️ một phần |
| Spam đề nghị | Một phiên hoạt động mỗi lúc, UI timeout 120 s, mặc định không auto-accept | ✅ `node/lib.rs` |
| Lộ khóa riêng | Identity `0600` trên Unix, ACL hồ sơ người dùng trên Windows | ⚠️ chưa dùng keystore hệ điều hành |

## 2. Chi tiết từng lớp

### 2.1 TLS và ghim fingerprint

- `Identity::server_config` / `client_config` chỉ bật
  `&rustls::version::TLS13` (`tls.rs:127`, `tls.rs:147`), không có đường cấu
  hình nào hạ xuống TLS 1.2.
- Phía server dùng `with_client_auth_cert`, phía client dùng
  `with_single_cert` ⇒ bắt buộc xác thực hai chiều ở mọi kết nối, kể cả kết nối
  dữ liệu phụ.
- `PinnedClientVerifier` / `PinnedServerVerifier` so sánh BLAKE3 của chứng chỉ
  với fingerprint mong đợi (`expected_fingerprint`) trước khi chấp nhận. Khi
  fingerprint không khớp, handshake thất bại trước khi có bất kỳ frame nào.
- Fingerprint dùng để ghim lấy từ: announcement multicast (khi đã thấy thiết
  bị), QR link, hoặc trust store.
- QR/PIN ghép đôi dùng token 32 byte sinh ngẫu nhiên
  (`random_pairing_secret`); SAS 6 chữ số suy ra từ hai chứng chỉ để người dùng
  so sánh. `PairClientOptions`/`PairServerOptions` redact PIN trong `Debug`
  (`pairing.rs:61`, `pairing.rs:102`).

Đã kiểm chứng bằng test loopback và hai tiến trình (`docs/benchmarks.md`):
PIN sai và QR bị sửa `fp` đều cho `AUTH_FAILED`/`fingerprint mismatch` và không
ghi trust store.

### 2.2 Quy tắc đường dẫn

`sparkdrop-engine/src/paths.rs`:

- `MAX_REL_PATH_LEN = 1024`, `MAX_DEPTH = 64`.
- Từ chối component rỗng, `.`, `..`; từ chối `:` (ổ đĩa Windows hoặc alternate
  data stream).
- `safe_join` chuẩn hóa từng component, sau đó kiểm tra kết quả vẫn nằm dưới
  `root` và không còn `Component::ParentDir`.
- Dấu phân cách `\` được coi như `/` để manifest Windows không tạo đường dẫn
  lạ trên Unix và ngược lại.

`sparkdrop-net/src/session.rs`:

- Mỗi entry manifest đi qua `validate_rel_path` + `safe_join`
  (`session.rs:2770`).
- `ensure_plain_parents` từ chối thư mục cha là symlink.
- `resolve_directory` chỉ xóa symlink khi policy là `Overwrite`; còn lại trả
  `PATH_INVALID`.
- Tập `paths` chặn hai entry trỏ cùng một đích (`duplicate manifest path`).
- File tạm luôn nằm cạnh đích (`part_path`) và được đổi tên sau khi hash khớp.

### 2.3 Hạn mức dữ liệu

| Giới hạn | Giá trị | Nơi đặt |
|---|---|---|
| Payload một frame | 16 MiB + 64 | `proto/frame.rs` |
| Batch | 4 MiB, 4096 file | `proto/batch.rs` |
| Trang manifest | 1000 entry | `proto/control.rs` |
| Trang resume | 4096 entry | `proto/control.rs` |
| Tổng item mỗi phiên | 5.000.000 | `proto/control.rs`, `session.rs` |
| Tổng byte mỗi phiên | 1 TiB, thấp hơn nếu đĩa trống ít | `session.rs` |
| Gói discovery | 1024 byte, tên ≤ 255 | `net/discovery.rs` |

Người nhận cộng dồn `offered_bytes` khi duyệt manifest và trả
`LIMIT_EXCEEDED` ngay khi vượt `max_bytes`, nên một manifest khai khống không
thể làm ghi quá dung lượng cho phép. `FREE_SPACE_RESERVE = 64 MiB` giữ lại
khoảng trống cho hệ điều hành.

Kích thước chunk khai trong manifest bị chặn ở
`MAX_PAYLOAD_LEN - HASH_LEN` (`session.rs:3043`), và batch chỉ chấp nhận file
nhỏ hơn `BATCH_THRESHOLD` với `chunk_size == 0`.

### 2.4 Chống treo/treo kết nối

- Handshake TLS và frame `HELLO` đầu tiên trên kênh điều khiển có timeout 10 s;
  quá hạn thì đóng kết nối và quay lại vòng `accept` thay vì làm hỏng phiên
  đang chờ (`session.rs`, hằng `DATA_HELLO_TIMEOUT`).
- Sau `HELLO`, mỗi lần chờ thông điệp kế tiếp (thường là `OFFER`) có timeout
  30 s (`OFFER_WAIT_TIMEOUT`). Peer qua TLS rồi im lặng bị ngắt, không giữ chỗ
  của thiết bị khác. Thời gian phục vụ `PROBE` không bị tính vào timeout này.
- `ConnectionLimiter`: token bucket theo địa chỉ IP, burst 8 kết nối điều khiển
  và sau đó 1 kết nối mỗi 2 s (`CONNECT_BURST`, `CONNECT_INTERVAL`). Vượt hạn
  mức thì đóng socket trước khi bắt tay TLS. Node tạo một limiter cho cả tiến
  trình vì `receive_once` trả về sau mỗi phiên.
- Vòng `accept` chỉ xử lý một kết nối điều khiển tại một thời điểm, nên không
  cần semaphore cho số kết nối đồng thời; bảng theo dõi bị giới hạn 256 địa chỉ
  và loại địa chỉ ít dùng gần nhất khi đầy.
- Kênh dữ liệu: TLS handshake + `DATA_HELLO` cũng 10 s.
- Chờ ACK: 60 s. Cửa sổ reconnect: 5 phút, backoff tối đa 30 s.
- Ghép đôi: 300 s (`PAIR_TIMEOUT`).
- Đề nghị nhận: UI có 120 s để trả lời (`UI_TIMEOUT`), sau đó tự hủy.

### 2.5 Log và quyền riêng tư

- Rust core không ghi nội dung file ở bất kỳ đâu; `docs/benchmarks.md` và log
  CLI chỉ in đường dẫn/kích thước/hash.
- `Debug` của `PairClientOptions`/`PairServerOptions` thay PIN bằng
  `<redacted>`.
- Đường dẫn trong thông báo lỗi gửi cho đối tác là đường dẫn tương đối trong
  manifest, không phải đường dẫn tuyệt đối của máy nhận.

### 2.6 Android

- File nhận nằm trong `getExternalFilesDir(DIRECTORY_DOWNLOADS)/SparkDrop`,
  không cần quyền bộ nhớ và không lộ qua MediaStore cho tới khi người dùng bấm
  “Lưu vào Downloads”.
- “Lưu vào Downloads” trên API 29+ ghi qua `MediaStore.Downloads` với
  `IS_PENDING=1` rồi `IS_PENDING=0`, nên tệp chưa hoàn chỉnh không hiện ra.
  API ≤ 28 dùng thư mục Downloads công khai với quyền
  `WRITE_EXTERNAL_STORAGE` giới hạn `maxSdkVersion="28"`.
- Không tự mở file sau khi nhận: `openPath` chỉ chạy từ thao tác người dùng và
  cấp `FLAG_GRANT_READ_URI_PERMISSION` cho đúng một URI qua FileProvider.
- SAF copy tên file qua `uniqueTarget`, thay ký tự cấm (`/ \ : * ? " < > |`),
  nên tên do peer đặt không thể thoát khỏi `cacheDir/picked`.

## 3. Fuzz và property test

- `cargo-fuzz` target cho `Frame`, `ControlMessage`, `decode_batch`,
  `Announcement`, `PairingTicket`/`parse_fingerprint` nằm ở `core/fuzz`.
  Trên Windows không chạy libFuzzer; workflow `.github/workflows/fuzz.yml`
  chạy 60 giây mỗi target trên Linux hằng tuần.
- `proptest` chạy trên mọi nền tảng:
  - `sparkdrop-proto/tests/properties.rs`: header/frame/control/batch không
    panic với dữ liệu tùy ý, round-trip frame và batch.
  - `sparkdrop-net/tests/parsers.rs`: announcement, pairing ticket, fingerprint
    và địa chỉ peer không panic.

**Lỗi tìm được trong đợt rà soát:** `parse_fingerprint` cắt chuỗi theo byte
(`&cleaned[start..start + 2]`) trong khi chỉ kiểm tra độ dài byte, nên một
chuỗi 64 byte chứa ký tự UTF-8 nhiều byte (ví dụ U+10000) làm panic tại
`tls.rs:233`. Chuỗi này có thể đến từ QR link hoặc tham số dòng lệnh. Đã sửa
bằng kiểm tra `is_ascii()` trước khi cắt, thêm test hồi quy
(`"𐀀".repeat(64)` phải trả lỗi) và giữ seed proptest.

## 4. Rủi ro còn lại

| # | Rủi ro | Mức | Khuyến nghị |
|---|---|---|---|
| R3 | Khóa riêng lưu trong file, chưa dùng DPAPI/Keychain/Keystore | Trung bình | M10: bọc identity bằng keystore nền tảng |
| R4 | Announcement không có chữ ký; ai trong LAN cũng phát được tên/port giả | Thấp (đã có fingerprint + SAS) | Ký announcement bằng khóa thiết bị nếu cần chống spam hiển thị |
| R5 | Chưa có test mạng xấu bằng `netem` (chỉ loopback) | Trung bình | Chạy B6 với `tc netem` trên Linux trước beta |
| R6 | Soak 24 giờ mới chạy rút gọn 20 s trên Windows | Trung bình | Chạy đủ 24 giờ trên máy build trước phát hành |
| R7 | Rate limit chỉ áp dụng cho node nhận (`receive_loop`); CLI `receive` một lần và `pair --listen` không dùng limiter | Thấp | Chấp nhận: CLI là công cụ dev, ghép đôi đã có `PAIR_TIMEOUT` 300 s |

Đã xử lý trong đợt này:

- **R1** – thêm `ConnectionLimiter` theo IP (burst 8, sau đó 1/2 s) và giới hạn
  256 địa chỉ; số kết nối đồng thời vốn đã là 1 do vòng `accept` tuần tự.
- **R2** – timeout 30 s cho bước chờ `OFFER` sau `HELLO`.

## 5. Checklist trước phát hành

- [x] TLS 1.3-only, mutual auth, ghim fingerprint
- [x] `validate_rel_path` + `safe_join` + chặn symlink
- [x] Hạn mức frame/batch/manifest/packet
- [x] Timeout handshake và ACK
- [x] Rate limit kết nối điều khiển theo IP (R1)
- [x] Timeout bước chờ `OFFER` (R2)
- [x] Fuzz target + workflow Linux
- [x] Property test chạy trên Windows
- [ ] Keystore hệ điều hành cho khóa riêng (R3)
- [ ] Soak 24 giờ đầy đủ (R6)
- [ ] `netem`: mất gói 1–5 %, trễ cao (R5)
