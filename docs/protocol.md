# Meshgate Protocol — v4 (draft)

> Trạng thái: **draft**, phần control, đa kết nối dữ liệu, manifest theo trang,
> batch và resume bền vững đã chạy ở M4. Mã nguồn thực thi:
> `core/crates/meshgate-proto`. Mọi thay đổi phá tương thích phải tăng
> `PROTOCOL_VERSION` hoặc thêm capability flag.

## 0. Trạng thái triển khai

| Phần | Trạng thái |
|---|---|
| Frame header + giới hạn payload | ✅ M0 |
| Control message (postcard) | ✅ M1 |
| HELLO/HELLO_ACK, OFFER/ACCEPT/REJECT | ✅ M1 |
| CHUNK + BLAKE3, FILE_DONE, SESSION_DONE/RESULT | ✅ M1 |
| Mutual TLS 1.3 + fingerprint pinning | ✅ M1 |
| Nhiều kết nối dữ liệu, `session_token`, DATA_HELLO/DATA_READY | ✅ M2 |
| CHUNK_ACK gộp, giới hạn in-flight 2×chunk | ✅ M2 |
| Hàng đợi chunk dùng chung + số luồng thích ứng | ✅ M2 |
| Manifest theo trang, batch file nhỏ, thư mục, mtime | ✅ M3 |
| Journal resume bền vững, RESUME_QUERY/RESUME_STATE | ✅ M4 |
| PAUSE/RESUME/CANCEL | ✅ M4 |
| Tự kết nối lại (backoff 1…30 s, tối đa 5 phút) | ✅ M4 |
| Heartbeat: trả lời PING/PONG | ✅ M4 |
| Heartbeat: chủ động gửi PING định kỳ | ⏳ M5 |
| mDNS/UDP discovery, QR pairing | ⏳ M5 |

M2 tách N kết nối dữ liệu khỏi kết nối control. Mỗi kết nối dữ liệu phải gửi
đúng `session_token` trong `DATA_HELLO`, và phải dùng cùng chứng chỉ với kết
nối control. `ACCEPT` không chứa `save_path`; bên nhận tự quyết định thư mục.

M3 gửi `OFFER` chỉ còn phần tóm tắt; danh sách file/thư mục đi sau trong các
`MANIFEST_PAGE` song song với dữ liệu. File nhỏ hơn 256 KiB được gom vào
`BATCH`, file lớn hơn dùng `CHUNK`. Bên nhận tạo cây thư mục, xử lý trùng tên
theo `conflict_policy`, khôi phục `mtime` và kiểm tra dung lượng trống trước
khi nhận.

M4 thêm `session_id` 16 byte vào `OFFER`/`ACCEPT`, cờ `resume`, và journal
append-only ở bên nhận. Sau khi mất kết nối, bên gửi hỏi `RESUME_QUERY`, nhận
`RESUME_STATE` theo trang, rồi chỉ gửi các chunk còn thiếu. Journal sống trong
`<thư-mục-nhận>/.meshgate-state/` nên resume được cả khi app khởi động lại.

## 1. Tổng quan

Mỗi phiên gồm **1 kết nối điều khiển** (control) và **N kết nối dữ liệu** (data). Tất cả đều là TLS 1.3 mutual, xác thực bằng fingerprint chứng chỉ tự ký. Không có chế độ truyền rõ.

```
Sender                                  Receiver
  │── TLS connect (control) ───────────▶ │
  │── HELLO (version, caps, identity) ─▶ │
  │◀─ HELLO_ACK ──────────────────────── │
  │── OFFER (summary) ──────────────────▶ │  UI: accept dialog
  │◀─ ACCEPT (session_token, policy) ──── │
  │── data[1..N]: TLS connect ──────────▶ │
  │── DATA_HELLO (session_token) ───────▶ │
  │── MANIFEST_PAGE ... ────────────────▶ │  parallel with data
  │── CHUNK / BATCH ... ────────────────▶ │
  │◀─ CHUNK_ACK ... ───────────────────── │
  │── FILE_DONE ────────────────────────▶ │
  │── SESSION_DONE ─────────────────────▶ │
  │◀─ SESSION_RESULT ──────────────────── │
```

- Transport: TCP, `TCP_NODELAY`, buffer 4 MiB nếu hệ điều hành cho phép.
- TLS 1.3, cipher ưu tiên AES-256-GCM (có AES-NI), fallback ChaCha20-Poly1305.
- Heartbeat control: `PING` mỗi 5 s; thiếu `PONG` 15 s → mất kết nối (M5). M4
  đã trả lời `PING` bằng `PONG`.
- Reconnect: backoff 1, 2, 4 … 30 s trong 5 phút; sau đó trả lỗi và giữ journal
  để lần chạy sau resume. Lỗi TLS/fingerprint không được thử lại.
- Kết nối data chỉ hợp lệ khi gửi đúng `session_token` trong `DATA_HELLO` ở 10 s đầu; bên nhận trả `DATA_READY`.
- M2 dùng 2 luồng dữ liệu lúc bắt đầu và thêm dần tới 8 (desktop) / 4 (mobile)
  khi throughput tăng ≥ 10%; thử thêm mà không tăng thì bỏ luồng vừa thêm.

## 2. Mã hóa nhị phân

- Little-endian cho mọi số nguyên.
- Chuỗi: `u16` độ dài byte + UTF-8 (manifest dùng `u32`).
- Không dùng JSON trên đường truyền.
- Bitmap chunk: `ceil(n/8)` byte, bit 1 = đã nhận và đã xác minh.

### 2.1 Frame header — 20 byte

| Offset | Size | Field | Ghi chú |
|---|---|---|---|
| 0 | 1 | `type` | Xem bảng 2.2 |
| 1 | 1 | `flags` | Bit 0: compressed; bit 1: last chunk; bit 2: batch; 3–7 dự phòng |
| 2 | 2 | `reserved` | Phải là 0; bỏ qua nếu khác để tiến hóa |
| 4 | 4 | `file_id` | 0 nếu frame không thuộc file |
| 8 | 8 | `offset` | Byte offset trong file, hoặc chunk index với ACK |
| 16 | 4 | `payload_len` | Tối đa 16 MiB + 64 |
| 20 | … | payload | |

Parser **không cấp phát** dựa trên `payload_len` trước khi kiểm tra giới hạn. `type` lạ → đóng kết nối với `ERROR(VERSION_MISMATCH)`.

### 2.2 Frame types

| Type | Tên | Kênh | Payload |
|---|---|---|---|
| `0x01` | `HELLO` / `HELLO_ACK` | control | `u16 version`, `u32 caps`, device info (xem 3) |
| `0x02` | `OFFER` / `ACCEPT` / `REJECT` | control | Offer summary / token + session id + policy / error code |
| `0x03` | `MANIFEST_PAGE` | control | Một trang manifest (postcard) |
| `0x04` | `CHUNK` | data | Dữ liệu + 32 byte BLAKE3 |
| `0x05` | `BATCH` | data | Nhiều file nhỏ + hash từng file |
| `0x06` | `CHUNK_ACK` | data | Bitmap/offset đã nhận, gộp |
| `0x07` | `FILE_DONE` / `FILES_DONE` | control | `file_id`, `file_digest` / danh sách |
| `0x08` | `RESUME_QUERY` / `RESUME_STATE` | control | `session_id` / các trang bitmap + hash |
| `0x09` | `PAUSE` / `RESUME` | control | `session_id` |
| `0x0A` | `CANCEL` | control | `session_id`, lý do |
| `0x0B` | `ERROR` | control | `u16 code`, `u16 len`, UTF-8 |
| `0x0C` | `PING` / `PONG` | control | `u64 nonce` |
| `0x0D` | `SESSION_DONE` / `SESSION_RESULT` | control | Tổng kết |

## 3. Danh tính và handshake

### 3.1 Danh tính

- Mỗi thiết bị sinh Ed25519 keypair lần chạy đầu; lưu trong Keychain/Keystore/DPAPI, fallback file quyền hạn chế.
- Chứng chỉ tự ký chứa public key; `fingerprint = SHA-256(DER)`.
- `device_id = 16 byte đầu fingerprint`.
- `SAS = 6 chữ số` suy ra từ `SHA-256(fp_a || fp_b || session_nonce)`, cả hai phía tính giống nhau.

### 3.2 HELLO

```text
u16  protocol_version = 4
u16  min_supported_version = 4
u32  capabilities          // bitmask
u8   platform              // 0 windows, 1 macos, 2 android, 3 ios, 4 unknown
u16  name_len
u8[] name_utf8
u8[32] cert_fingerprint
u8[16] device_id
```

Capabilities v4: `0x0001` batch, `0x0002` zstd, `0x0004` resume, `0x0008` adaptive threads, `0x0010` QR pairing. Bản M4 quảng bá `batch | adaptive threads | resume`; `zstd` và `QR` chưa bật.

Bản M4 gửi `min_supported_version = 4`: peer cũ hơn bị từ chối trước khi
`ACCEPT`, vì layout `OFFER` đổi (thêm `session_id` và `resume`).

`HELLO_ACK` cùng cấu trúc, kèm `session_nonce` 16 byte.

## 4. Offer và manifest

### 4.1 OFFER

```text
u8[16] session_id        // ổn định qua mọi lần resume
u8     resume            // 1 nếu đang tiếp tục phiên cũ
u16    name_len
u8[]   session_name
u8     scanning          // 1 nếu vẫn đang quét
u64    estimated_bytes   // 0 nếu chưa biết
u64    estimated_items   // 0 nếu chưa biết
```

Người nhận hiển thị hộp thoại ngay khi nhận OFFER. Các con số chỉ là ước lượng;
danh sách thật đến sau trong manifest và người nhận áp giới hạn tăng dần.

`session_id` do bên gửi sinh ngẫu nhiên cho phiên mới và giữ nguyên khi resume.
CLI in id này để lần chạy sau dùng `--resume <32-hex>`.

### 4.2 ACCEPT

```text
u8[32] session_token
u8[16] session_id        // phải khớp OFFER
u8     conflict_policy   // 0 ask, 1 skip, 2 overwrite, 3 rename, 4 skip-identical
```

Nếu `OFFER.resume = 1` mà bên nhận không có journal cho `session_id`, bên nhận
trả `REJECT(REJECTED)` thay vì lặng lẽ bắt đầu phiên mới.

Mặc định của CLI/`ReceiveOptions` là `rename`; `--overwrite` và `--skip` đổi
chính sách. `skip-identical` so kích thước và digest sau khi nhận.

### 4.3 Manifest page

Mỗi trang tối đa **1.000 mục** (`MAX_MANIFEST_PAGE`), mã hóa postcard, các
trang gửi lần lượt; `last = true` đánh dấu trang cuối. `file_id` tăng dần theo
đúng thứ tự manifest, bắt đầu từ 1.

| Field | Type | Ghi chú |
|---|---|---|
| `file_id` | u32 | Bắt đầu từ 1, cấp tuần tự trong manifest |
| `rel_path` | String | NFC, `/`, không bắt đầu bằng `/` |
| `kind` | u8 | 0 file, 1 dir |
| `size` | u64 | Byte; 0 với thư mục |
| `mtime` | i64 | Giây Unix, 0 nếu không biết |
| `chunk_size` | u32 | 0 với thư mục, file rỗng và file thuộc batch |
| `batch_id` | u32 | 0 nếu không thuộc batch |

Giới hạn bên nhận: 5.000.000 mục/phiên (`MAX_MANIFEST_ITEMS`), path ≤ 1.024
byte, độ sâu ≤ 64, path không trùng, và tổng dung lượng khai báo ≤ dung lượng
trống (trừ hao 64 MiB) hoặc `max_bytes` của phiên.

## 5. Chunk, batch, ACK

### 5.1 Kích thước

| Loại | Desktop | Mobile |
|---|---|---|
| File ≥ 64 MiB | 4 MiB | 2 MiB |
| File < 64 MiB | 1 chunk = kích thước file | như desktop |
| File < 256 KiB | batch (≤ 4 MiB/batch, ≤ 4.096 file) | như desktop |

Quy tắc nằm trong `meshgate-engine::chunk_size_for` (`BATCH_THRESHOLD`,
`LARGE_FILE_THRESHOLD`). File rỗng vẫn nằm trong manifest và được gửi bằng
batch; digest của file rỗng là BLAKE3 của chuỗi rỗng.

### 5.2 CHUNK

```text
u8[] data                 // payload_len - 32
u8[32] blake3(data)
```

- `offset` = byte offset; `file_id` bắt buộc.
- Bên nhận kiểm tra hash trước khi ghi; sai → không ACK, yêu cầu gửi lại.
- Bên gửi giữ tối đa `2 × chunk_size` in-flight mỗi kết nối. Với file thuộc
  batch, cửa sổ là `2 × MAX_BATCH_BYTES` để một batch 4 MiB vừa một lượt.

### 5.3 CHUNK_ACK

Gộp theo lô (tối đa 8 chunk hoặc 250 ms):

```text
u32 ack_count
{ u32 file_id, u64 offset, u32 len } × ack_count
```

M2 flush sớm hơn (2 chunk) để cửa sổ `2 × chunk_size` không bị chờ hết 250 ms.
Mỗi kết nối dữ liệu có cửa sổ in-flight riêng; chunk chưa ACK khi kết nối rớt
được đưa lại hàng đợi ở M4. Bên gửi không dựa vào bộ nhớ ACK sau khi rớt: lần
kết nối lại, bitmap lấy từ `RESUME_STATE`, nên tối đa một chunk đang bay mỗi
luồng bị gửi lại.

Bitmap resume dùng offset chunk index thay vì byte offset.

### 5.4 BATCH

```text
u32 entry_count                    // ≤ 4.096
{ u32 file_id, u32 len, u8[32] hash } × entry_count
u8[] concatenated_contents         // ≤ 4 MiB, tổng len khớp
```

`hash` là BLAKE3 của nội dung từng file. Bên nhận kiểm tra toàn bộ header và
độ dài trước khi cắt payload, xác minh từng file, rồi ghi và gửi một ACK cho
cả batch. File nhỏ được ghi trực tiếp vào đích (không fsync từng file); digest
được đối chiếu qua `FILES_DONE`. ACK của batch dùng `file_id` + `offset 0` +
`len` của từng file để bên gửi hoàn tất.

### 5.5 Toàn vẹn file

`file_digest = BLAKE3( concat(chunk_hash[0..n]) )`, gửi trong `FILE_DONE`. Với
file thuộc batch, digest là BLAKE3 của dữ liệu file; bên gửi gom tất cả
`FileDone` của một batch vào `FILES_DONE` để tránh một frame control cho mỗi
file nhỏ. Bên nhận tự tính và so sánh; sai → `HASH_MISMATCH`, giữ file tạm để
điều tra.

Ngoài ra mỗi phiên có **session digest** = BLAKE3 nối tiếp digest của mọi file
theo đúng thứ tự manifest (bỏ qua thư mục). `SESSION_DONE` và `SESSION_RESULT`
mang cùng giá trị này; lệch → phiên thất bại.

## 6. Resume

### 6.1 Journal bền vững

- Dữ liệu dở nằm trong `<name>.meshgate-part` cạnh file đích.
- Trạng thái nằm trong `<thư-mục-nhận>/.meshgate-state/<32-hex>.journal`, gắn với
  `session_id`, không nằm cạnh từng file (tránh quá nhiều file trạng thái với
  phiên hàng triệu file).
- Journal append-only. Header `MGSJ1\0` + 16 byte `session_id`; mỗi bản ghi:
  `u32 len` + payload postcard + `u8[32] BLAKE3(payload)`. Bản ghi hỏng ở cuối
  (ghi dở khi tắt máy) bị bỏ qua; khi mở lại để ghi tiếp, đuôi hỏng bị cắt bỏ.
- Các bản ghi: `Target` (đường đích đã chọn, kích thước, `chunk_size`,
  `batch_id`, cờ `skip`), `Chunk` (`file_id`, `index`, hash BLAKE3),
  `FileComplete` (`file_id`, digest), `Reset` (quên một file).
- Flush mỗi 32 bản ghi hoặc 1 s, và luôn flush khi pause, cancel hoặc mất kết
  nối. Thứ tự ghi: ghi/rename file xong trước, rồi mới ghi `FileComplete`; nếu
  chết giữa hai bước, lần resume sau sẽ gửi lại file thay vì tin nhầm.
- Journal bị xóa khi phiên nhận xong.

### 6.2 Trao đổi resume

```text
RESUME_QUERY   { u8[16] session_id }
RESUME_STATE   { u8[16] session_id, ResumeEntry[] entries, bool last }
ResumeEntry    { u32 file_id, bool completed, Option<[u8;32]> digest,
                 Vec<u8> chunks, Vec<[u8;32]> hashes }
```

- `chunks` là bitmap một bit/chunk, bit 1 = đã ghi và đã xác minh hash; rỗng với
  file một chunk, file rỗng và file thuộc batch.
- `hashes[i]` là hash chunk `i`; `[0; 32]` nghĩa là chưa có. Nhờ vậy bên gửi
  dựng lại được session digest mà không phải đọc lại file.
- `completed = true` kèm `digest` cho file đã xong (kể cả file trong batch).
- Mỗi trang tối đa 4.096 mục (`MAX_RESUME_PAGE`); trang cuối có `last = true`.

### 6.3 Quy trình

1. Mất kết nối → bên gửi backoff rồi kết nối lại, gửi `HELLO`/`OFFER` với cùng
   `session_id` và `resume = 1`.
2. Bên nhận nạp journal, trả `ACCEPT`, rồi trả lời `RESUME_QUERY` bằng các trang
   `RESUME_STATE`.
3. Bên gửi đặt lại bitmap theo trạng thái nhận được (không tin bộ nhớ của chính
   nó) và chỉ đưa các chunk thiếu vào hàng đợi.
4. Trước khi tin bitmap của một file đang dở, bên nhận đọc lại tối đa 16 chunk
   cuối đã ghi và so hash; lệch hoặc thiếu `.meshgate-part` → ghi `Reset` và
   nhận lại cả file.
5. Xong file: kiểm tra `file_digest`, đặt `mtime`, đổi tên `.meshgate-part`,
   ghi `FileComplete`.
6. Resume sau khi tắt app: bên gửi chạy lại với `--resume <session_id>`; bên
   nhận chỉ cần cùng thư mục đích để tìm thấy journal.

## 7. Điều khiển phiên

```
Idle → Offered → Accepted → Transferring ⇄ Paused → Verifying → Completed
                                                  ↘ Failed / Cancelled
```

- `PAUSE` / `RESUME` / `CANCEL` hợp lệ ở mọi trạng thái active; idempotent.
- Bên gửi gửi `PAUSE`/`RESUME`; hai bên dừng/tiếp tục lấy việc từ hàng đợi.
  `CANCEL` là terminal: bên nhận flush journal và echo `CANCEL` lại trước khi
  đóng; bên gửi không bao giờ tự kết nối lại một phiên đã hủy.
- `SESSION_DONE` (sender) → `SESSION_RESULT` (receiver) gồm số file, byte,
  số file/byte bị bỏ qua, session digest và thời gian.
- Chính sách trùng tên: `rename` (mặc định) tạo `name (1).ext`, `name (2).ext`;
  `skip` giữ file cũ; `overwrite` thay thế; `skip-identical` so digest.
- Thư mục được tạo trước, `mtime` thư mục khôi phục sau cùng (sau khi file
  bên trong đã ghi xong).
- Mã lỗi:

| Code | Tên | Gợi ý UI |
|---|---|---|
| 1 | `REJECTED` | Người nhận từ chối |
| 2 | `VERSION_MISMATCH` | Cập nhật ứng dụng |
| 3 | `AUTH_FAILED` | Fingerprint không khớp |
| 4 | `DISK_FULL` | Chọn thư mục khác |
| 5 | `PATH_INVALID` | Tên/tệp không hợp lệ |
| 6 | `LIMIT_EXCEEDED` | Phiên quá lớn |
| 7 | `HASH_MISMATCH` | Gửi lại file |
| 8 | `IO_ERROR` | Kiểm tra ổ đĩa |
| 9 | `CANCELLED` | Người dùng hủy |
| 10 | `TIMEOUT` | Kiểm tra mạng |

## 8. Bảo mật

- Mutual TLS bắt buộc; không có ngoại lệ "trust first use" im lặng.
- Fingerprint lạ → yêu cầu SAS; fingerprint đổi so với trust store → chặn.
- Giới hạn: 8 kết nối chưa xác thực/thiết bị, handshake ≤ 5 s, frame ≤ 16 MiB + 64.
- Chống path traversal: từ chối `..`, absolute path, NUL, ký tự điều khiển; chuẩn hóa Windows; mọi path sau chuẩn hóa phải nằm trong thư mục lưu.
- Không log nội dung file; path trong log được rút gọn.
- Giới hạn đề nghị chờ: 3/thiết bị; có thể chặn thiết bị.

## 9. Tiến hóa giao thức

- `reserved` và bit `flags` chưa dùng phải bỏ qua nếu không nằm trong capability đã thỏa thuận.
- Thêm frame type mới phải kèm capability; bên không hỗ trợ trả `ERROR(VERSION_MISMATCH)` thay vì treo.
- Không đổi ý nghĩa trường đã có. Mọi thay đổi phá vỡ → version mới + negotiation.

## 10. Việc còn mở

- Có cần mã hóa metadata manifest không (hiện đã nằm trong TLS).
- Có dùng QUIC ở v2 không (đo ở M9).
- Định dạng QR pairing (JSON vs CBOR) — chốt ở M5.
