# SparkDrop Protocol — v6 (draft)

> Trạng thái: **draft**, phần control, đa kết nối dữ liệu, manifest theo trang,
> batch, resume bền vững, discovery, ghép đôi PIN/QR và tin nhắn chat đã chạy.
> Mã nguồn thực thi: `core/crates/sparkdrop-proto` và `core/crates/sparkdrop-net`.
> Mọi thay đổi phá tương thích phải tăng `PROTOCOL_VERSION` hoặc thêm capability
> flag.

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
| Heartbeat: chủ động gửi PING định kỳ | ⏳ M6 |
| mDNS/UDP discovery, QR/PIN pairing | ✅ M5 |
| Kho tin cậy SQLite, cảnh báo đổi fingerprint | ✅ M5 |
| Chat trên kênh control (`0x0F`, `CAP_CHAT`), lưu cục bộ | ✅ v6 |
| Nhiều phiên nhận song song, giữ thiết bị qua khoảng trống discovery ngắn | ✅ v6 |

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
`<thư-mục-nhận>/.sparkdrop-state/` nên resume được cả khi app khởi động lại.

M5 thêm discovery (mDNS + UDP multicast), handshake `PAIR_*` trên một kết nối
mutual TLS riêng, mã SAS 6 chữ số và kho tin cậy SQLite. `PROTOCOL_VERSION = 5`;
peer v4 bị từ chối trước `OFFER`.

v6 thêm tin nhắn chat trên kết nối control sau `HELLO_ACK` (`CHAT`/`CHAT_ACK`,
frame `0x0F`, capability `CAP_CHAT = 0x0040`) và lưu lịch sử chat vào SQLite cục
bộ. `PROTOCOL_VERSION = 6`; peer v5 bị từ chối trước `OFFER`. Máy nhận dùng
chung một listener mutual TLS cho nhiều phiên chuyển tệp và chat đồng thời, định
tuyến các kết nối data theo `session_token`. Thiết bị được coi là online khi
còn announce trong 5 s gần nhất; nếu im lặng quá 3 s node kiểm tra thêm bằng một
probe TLS mutual ghim fingerprint tới cổng điều khiển của peer kèm `PING`/`PONG`
để xác nhận đúng danh tính, và chỉ báo offline sau 8 s không có bằng chứng sống
hoặc khi probe thất bại (mất gói multicast đơn lẻ không làm thiết bị nhảy
offline). Bản ghi discovery cũ hơn thời điểm probe thất bại bị bỏ qua. Sau đó
thiết bị đã ghép đôi chuyển sang offline kèm địa chỉ đã nhớ thay vì biến mất.
Không có thay đổi wire protocol cho các hành vi discovery/probe này.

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
- Heartbeat control: `PING` mỗi 5 s; thiếu `PONG` 15 s → mất kết nối (M6). M4
  đã trả lời `PING` bằng `PONG`.
- Reconnect: backoff 1, 2, 4 … 30 s, thử lại chừng nào còn tiến độ trong 5 phút
  gần nhất (đo từ byte cuối cùng, không phải từ lúc bắt đầu phiên); sau đó trả
  lỗi và giữ journal để lần chạy sau resume. Lỗi TLS/fingerprint không được thử
  lại. Bên nhận chờ bên gửi quay lại tối đa 10 phút không tiến độ.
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
| `0x0C` | `PING` / `PONG` / `PROBE` / `PROBE_ACK` | control | `u64 nonce`; `PROBE` thêm `u64 bytes` + payload thô |
| `0x0D` | `SESSION_DONE` / `SESSION_RESULT` | control | Tổng kết |
| `0x0E` | `PAIR_REQUEST` / `PAIR_RESPONSE` / `PAIR_CONFIRM` | control | PIN/token, SAS, xác nhận |
| `0x0F` | `CHAT` / `CHAT_ACK` | control | `ChatMessage` / `message_id` (v6, `CAP_CHAT`) |

#### Đo thông lượng thô (`PROBE`)

Chẩn đoán dùng chính kết nối control mutual TLS thay vì mở cổng riêng:

```text
PROBE { nonce: u64, bytes: u64 }
<bytes> byte ngẫu nhiên (payload thô, cùng kết nối)
PROBE_ACK { nonce: u64 }
CANCEL { reason: "probe complete" }
```

- `PROBE`/`PROBE_ACK` dùng frame type `PING`; `bytes` bị chặn ở 256 MiB, mặc định 32 MiB.
- Bên nhận đọc đủ payload với timeout 60 s rồi trả `PROBE_ACK` cùng `nonce`; sai
  `nonce` hoặc quá hạn → đóng kết nối.
- Probe không tạo manifest, không ghi lịch sử, không tạo transfer và không được
  tính vào cảnh báo/throughput của phiên thật.


## 3. Danh tính và handshake

### 3.1 Danh tính

- Mỗi thiết bị sinh Ed25519 keypair lần chạy đầu; lưu trong Keychain/Keystore/DPAPI, fallback file quyền hạn chế.
- Chứng chỉ tự ký chứa public key; `fingerprint = SHA-256(DER)`.
- `device_id = 16 byte đầu fingerprint`.
- `PIN = BLAKE3("sparkdrop-pin-v1" || token) mod 1_000_000`, in thành 6 chữ số.
- `SAS = BLAKE3("sparkdrop-sas-v1" || min(fp_a, fp_b) || max(fp_a, fp_b)) mod 1_000_000`,
  in thành `123 456`. Hai phía tính giống nhau vì thứ tự fingerprint được sắp xếp.

### 3.2 HELLO

```text
u16  protocol_version = 6
u16  min_supported_version = 6
u32  capabilities          // bitmask
u8   platform              // 0 windows, 1 macos, 2 android, 3 ios, 4 unknown
u16  name_len
u8[] name_utf8
u8[32] cert_fingerprint
u8[16] device_id
```

Capabilities v6: `0x0001` batch, `0x0002` zstd, `0x0004` resume,
`0x0008` adaptive threads, `0x0010` QR pairing, `0x0020` pairing handshake,
`0x0040` chat trên kênh control. Bản v6 quảng bá
`batch | adaptive threads | resume | QR | pairing | chat`; `zstd` chưa bật.

Bản v6 gửi `min_supported_version = 6`: peer cũ hơn bị từ chối trước `OFFER`
vì capability, handshake ghép đôi và khung chat đổi.

`HELLO_ACK` cùng cấu trúc, mang danh tính của bên nhận.

### 3.3 Ghép đôi PIN/QR (`0x0E`)

Ghép đôi chạy trên một kết nối TCP + mutual TLS riêng, không dùng chung kết nối
transfer. Bên nhận sinh một `token` 32 byte ngẫu nhiên và suy ra PIN từ token;
token chỉ xuất hiện trong QR, PIN được đọc cho người dùng.

```text
Sender                                      Receiver
  │── TLS connect (mutual, optional fp pin) ─▶ │
  │── HELLO ─────────────────────────────────▶ │
  │◀─ HELLO_ACK ────────────────────────────── │
  │── PAIR_REQUEST { pin?, token? } ─────────▶ │
  │                                            │  trust store + PIN/token check
  │◀─ PAIR_RESPONSE { accepted, code, sas } ── │
  │── PAIR_CONFIRM { sas_ok } ───────────────▶ │
  │◀─ PAIR_CONFIRM { sas_ok } ──────────────── │
```

- `PAIR_REQUEST` mang `pin: Option<String>` và `token: Option<[u8; 32]>`; chỉ cần
  một trong hai khớp. So sánh PIN/token theo thời gian hằng.
- Nếu `device_id` đã có trong trust store nhưng fingerprint khác, bên nhận trả
  `ERROR(AUTH_FAILED)` trước khi kiểm tra PIN và đóng kết nối.
- `PAIR_RESPONSE` có `accepted`, `code`, `message`, `sas`. Bên gửi tính lại SAS
  từ hai fingerprint và phải khớp giá trị nhận được.
- Thiết bị đã tin cậy (`Trusted`) bỏ qua bước hỏi SAS; thiết bị lạ phải xác nhận
  cùng một SAS ở cả hai phía. Từ chối ở bất kỳ phía nào → `AUTH_FAILED`.
- Thành công: mỗi phía lưu `{device_id, name, platform, fingerprint, paired_at}`
  vào SQLite. `auto_accept` chỉ áp dụng cho thiết bị đã tin cậy.
- QR link: `sparkdrop://pair?host=<percent-encoded>&port=<u16>&fp=<64 hex>&token=<64 hex>[&kind=wifi|ethernet|usb|hotspot|wifi_direct|manual][&name=<percent-encoded>]`.
  Parser chấp nhận `ip` như bí danh của `host`, bỏ qua tham số lạ để tiến hóa,
  và từ chối trùng khóa/giá trị sai. `kind`/`name` chỉ là bootstrap cục bộ; không
  thay đổi frame hay `PROTOCOL_VERSION`. Nhập tay `host`/`host:port` (mặc định
  cổng 47200) + PIN là chế độ dự phòng khi QR hoặc mDNS không dùng được; địa chỉ
  IPv6 có thể kèm `%iface`/scope id.

### 3.4 Discovery

Hai cơ chế chạy song song và hợp nhất theo `device_id`:

| Cơ chế | Chi tiết |
|---|---|
| mDNS | Dịch vụ `_sparkdrop._tcp.local.`; TXT `id` (32 hex), `name`, `type` (windows/macos/android/ios/unknown), `ver` (u16), `app` (phiên bản ứng dụng, tuỳ chọn), `port` (u16), `fp` (64 hex) |
| UDP multicast | Nhóm `239.255.42.42`, cổng `47201`; gói nhị phân cùng nội dung; announce mỗi 1 s trong 10 s đầu, sau đó mỗi 2 s; danh sách online gồm thiết bị được nghe trong 5 s gần nhất (node xác nhận thêm bằng TCP nếu im lặng quá 3 s); xóa khỏi bảng sau 20 s |

Gói multicast:

```text
u8[4]  magic = "MGD1"
u8     wire_version = 1
u8[16] device_id
u16    protocol_version
u8     platform
u16    port
u8[32] fingerprint
u8     name_len
u8[]   name_utf8
# trailer tuỳ chọn, peer cũ bỏ qua
u8[4]  app_magic = "SDV1"
u8     app_len
u8[]   app_version_utf8
```

- Trailer `SDV1` chỉ xuất hiện khi peer biết phiên bản ứng dụng; peer cũ dừng
  đọc sau `name_utf8` nên không cần tăng `wire_version`. Trailer sai magic, độ
  dài 0/> 32 hoặc chứa ký tự điều khiển bị bỏ qua, không làm hỏng discovery.
- Phiên bản ứng dụng chỉ để hiển thị trên card thiết bị; không tham gia quyết
  định tin cậy hay tương thích giao thức.
- Gói > 1024 byte, sai magic/version, UTF-8 lỗi, hoặc `device_id` khác 16 byte
  đầu fingerprint đều bị bỏ qua.
- Announce phát trên mọi giao diện IPv4 đang hoạt động; bản ghi trùng
  `device_id` chỉ hiện một lần, hợp nhất địa chỉ và nguồn.
- Bản ghi không được nghe thấy trong 5 s bị ẩn khỏi danh sách online ngay (để
  thiết bị tắt/ngủ hiện offline kịp thời), nhưng vẫn nằm trong bảng tới 20 s để
  giữ địa chỉ qua khoảng trống ngắn; sau 20 s bị xóa khỏi bảng. Node không tin
  tuyệt đối vào multicast: sau 3 s im lặng nó thử TCP tới cổng điều khiển của
  peer, nên mất gói Wi-Fi không làm thiết bị online nhảy offline, còn thiết bị
  đã tắt bị báo offline sau tối đa 8 s. Discovery không cấp quyền tin cậy:
  fingerprint lấy từ đây chỉ dùng để pin TLS, quyết định cuối cùng vẫn là SAS và
  trust store.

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

Người nhận hiển thị hộp thoại ngay khi nhận OFFER, kể cả khi chưa ghép đôi với
bên gửi. Các con số chỉ là ước lượng;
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
trả `REJECT(REJECTED)` ("no durable state for this session") nhưng **vẫn tiếp tục
lắng nghe**. Bên gửi coi đây là resume thất bại: nó gửi lại `OFFER` với
`resume = 0` và giữ nguyên `session_id`, nên dòng lịch sử của người dùng vẫn hợp
lệ và file được gửi lại từ đầu thay vì báo lỗi.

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

Quy tắc nằm trong `sparkdrop-engine::chunk_size_for` (`BATCH_THRESHOLD`,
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

- Dữ liệu dở nằm trong `<name>.sparkdrop-part` cạnh file đích.
- Trạng thái nằm trong `<thư-mục-nhận>/.sparkdrop-state/<32-hex>.journal`, gắn với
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
   cuối đã ghi và so hash; lệch hoặc thiếu `.sparkdrop-part` → ghi `Reset` và
   nhận lại cả file.
5. Xong file: kiểm tra `file_digest`, đặt `mtime`, đổi tên `.sparkdrop-part`,
   ghi `FileComplete`.
6. Resume sau khi tắt app: bên gửi chạy lại với `--resume <session_id>`; bên
   nhận chỉ cần cùng thư mục đích để tìm thấy journal.
7. "Tiếp tục" không còn journal ở bên nhận → `REJECT` rồi bên gửi gửi lại với
   `resume = 0`, cùng `session_id`; UI báo "đã gửi lại từ đầu".

## 7. Điều khiển phiên

```
Idle → Offered → Accepted → Transferring ⇄ Paused → Verifying → Completed
                                                  ↘ Failed / Cancelled
```

- `PAUSE` / `RESUME` / `CANCEL` hợp lệ ở mọi trạng thái active; idempotent.
- Bên gửi gửi `PAUSE`/`RESUME`; hai bên dừng/tiếp tục lấy việc từ hàng đợi.
  `CANCEL` là terminal: bên nhận flush journal và echo `CANCEL` lại trước khi
  đóng; bên gửi không bao giờ tự kết nối lại một phiên đã hủy.
- Bên nhận cũng có thể gửi `CANCEL` (hủy từ UI máy nhận). Bên gửi nhận
  `CANCEL` dừng ngay với `CANCELLED`, không thử kết nối lại. Nếu phiên đang đứt
  và bên nhận đang chờ kết nối lại, lệnh hủy được xử lý trong vòng 100 ms thay
  vì giữ journal tới hết cửa sổ chờ.
- Nhiều tệp trong cùng một lệnh gửi chạy thành các phiên wire song song (tối đa
  4 đường cùng lúc, mỗi đường dùng `session_id` riêng) nhưng gộp thành một dòng
  tiến độ duy nhất ở UI; phần trăm/byte hoàn tất và số tệp được cộng từ các
  đường.
- `SESSION_DONE` (sender) → `SESSION_RESULT` (receiver) gồm số file, byte,
  số file/byte bị bỏ qua, session digest và thời gian.
- Lỗi phía nhận mà bên gửi không thể tự sửa (đĩa, path, hash) được gửi bằng
  `ERROR` trên kênh control trước khi đóng phiên, kèm 2 s chờ để frame kịp tới.
  Nhờ vậy bên gửi thấy nguyên nhân thật thay vì `10054` ("connection forcibly
  closed") — lỗi mạng đơn thuần vẫn không gửi `ERROR` để còn reconnect.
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

### 7.1 Tin nhắn chat (`0x0F`, v6)

Chat dùng lại kết nối control mutual TLS: sau `HELLO`/`HELLO_ACK`, hai bên có
thể gửi `CHAT` bất cứ lúc nào trên kết nối control. Đây là kênh hai chiều: máy
nhận cũng mở kết nối control tới máy kia để gửi tin, nên cả hai thiết bị cùng
lưu một lịch sử hội thoại cục bộ.

```text
Sender                                        Receiver
  │── TLS connect (control) ─────────────────▶ │
  │── HELLO ──────────────────────────────────▶ │
  │◀─ HELLO_ACK ────────────────────────────── │
  │── CHAT { message_id, sent_at, text, attachments } ─▶ │
  │                                                │  kiểm tra thiết bị tin cậy + giới hạn
  │◀─ CHAT_ACK { message_id } ─────────────────── │
  │◀─ ERROR { code: REJECTED, message } ───────── │  nếu từ chối
```

- `ChatMessage`: `message_id: [u8; 16]` (bên gửi tự sinh), `sent_at: i64` (Unix
  ms), `text: String`, `attachments: Vec<ChatAttachment>`. Mỗi
  `ChatAttachment` gồm `name`, `size`, `kind` (`image`/`video`/`audio`/`file`)
  và `transfer_id` (id phiên chuyển tệp đã gửi kèm, có thể rỗng).
- Giới hạn và kiểm tra ở cả hai phía: text tối đa 16 KiB UTF-8, không chứa NUL;
  không cho phép text rỗng nếu không có tệp đính kèm; tối đa 16 tệp đính kèm;
  `name` sau khi trim dài 1–255 byte, không ký tự điều khiển; `kind` lạ chuẩn
  hóa thành `file`; `transfer_id` tối đa 64 byte, không ký tự điều khiển.
- Chỉ thiết bị đã tin cậy (có trong trust store, đúng fingerprint) mới gửi được
  chat; thiết bị lạ nhận `ERROR { code: REJECTED }`. Bên gửi thử lại tối đa 2
  lần cách nhau 400 ms với lỗi kết nối tạm thời; lỗi từ chối/không tin cậy không
  thử lại.
- `ChatAck` chỉ xác nhận bên nhận đã lưu vào SQLite (ghi trùng `message_id` bị
  bỏ qua). Trạng thái `read` là trạng thái cục bộ của máy nhận, không có frame
  báo đã đọc trên đường truyền v6. Bản thân byte tệp đính kèm vẫn đi qua phiên
  chuyển tệp thường (`OFFER`...`SESSION_RESULT`), không nhét vào frame chat.

## 8. Bảo mật

- Mutual TLS bắt buộc; không có ngoại lệ "trust first use" im lặng.
- Fingerprint lạ → yêu cầu SAS; fingerprint đổi so với trust store → chặn.
- PIN/token ghép đôi dùng một lần; PIN 6 số chỉ là kênh phụ, QR mang token 32
  byte. So sánh PIN/token theo thời gian hằng. SAS phải khớp ở cả hai phía.
- Discovery không được dùng để bỏ qua SAS: bản ghi UDP/mDNS là dữ liệu chưa xác
  thực, chỉ dùng gợi ý địa chỉ và pin fingerprint tạm thời.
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
- Có cần xoay vòng/khôi phục danh tính thiết bị mà không đổi `device_id` không.
