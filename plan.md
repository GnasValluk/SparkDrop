# Kế hoạch xây dựng ứng dụng truyền file đa nền tảng qua mạng nội bộ

> Tên mã tạm: `xfer` (dùng cho tên crate, thư mục). Đổi tên sản phẩm sau, không ảnh hưởng kế hoạch.
> Stack: **Flutter (UI) + Rust (core)**. Nền tảng: Windows, macOS, Android, iOS.

---

## 1. Mục tiêu và phạm vi

### 1.1 Mục tiêu

Ứng dụng gửi file và thư mục giữa các thiết bị cùng WiFi / mạng LAN, trực tiếp (P2P), với:

- Tốc độ gần mức tối đa của đường truyền.
- Xử lý được file cực lớn (hàng trăm GB) và cực nhiều file (hàng triệu file nhỏ).
- Tiếp tục được sau khi rớt mạng hoặc tắt app.
- Bảo mật bằng mã hóa đầu cuối và xác thực thiết bị.

### 1.2 Trong phạm vi (v1)

- Tìm thiết bị tự động trong LAN, kết nối thủ công bằng IP hoặc QR.
- Gửi file, thư mục, nhiều mục cùng lúc; nhận về thư mục tùy chọn.
- Truyền đa luồng, chia chunk, kiểm tra toàn vẹn, resume.
- Ghép đôi và danh sách thiết bị tin cậy.
- Giao diện tiếng Việt và tiếng Anh.

### 1.3 Ngoài phạm vi (v1)

- Truyền qua Internet (ngoài LAN), tài khoản, đồng bộ nền liên tục.
- Chia sẻ clipboard, tin nhắn, điều khiển từ xa.
- Share extension và context menu hệ điều hành (để giai đoạn mở rộng).

### 1.4 Chỉ số thành công (KPI)

Các giá trị khởi điểm, hiệu chỉnh sau khi có số liệu đo thật ở M0.

| Chỉ số | Mục tiêu |
|---|---|
| Throughput 1 file lớn, desktop ↔ desktop | ≥ 90% băng thông TCP thô giữa 2 máy |
| Throughput 1 file lớn, có thiết bị di động | ≥ 80% băng thông TCP thô |
| RAM đỉnh (mọi kích thước dữ liệu) | < 150 MB desktop, < 100 MB mobile |
| 100.000 file × 4 KB, SSD desktop | ≥ 3.000 file/giây |
| Resume sau ngắt kết nối | Tiếp tục đúng chunk dừng, 0 byte gửi lại thừa quá 1 chunk/luồng |
| Sai lệch dữ liệu | 0 (mọi file khớp hash sau truyền) |
| Thời gian từ chọn file đến byte đầu tiên | < 2 giây (thiết bị đã ghép đôi) |

---

## 2. Yêu cầu

### 2.1 Chức năng

| Mã | Yêu cầu |
|---|---|
| FR-01 | Hiển thị danh sách thiết bị gần đó, tự cập nhật khi thiết bị vào/ra mạng |
| FR-02 | Gửi file, thư mục, nhiều mục (chọn hoặc kéo-thả trên desktop) |
| FR-03 | Người nhận thấy hộp thoại xác nhận: tên thiết bị, mã xác thực ngắn, số file, dung lượng |
| FR-04 | Hiển thị tiến độ, tốc độ, ETA theo phiên và theo từng file |
| FR-05 | Tạm dừng, tiếp tục, hủy phiên ở cả hai phía |
| FR-06 | Resume tự động khi rớt kết nối; resume thủ công sau khi tắt app |
| FR-07 | Xử lý trùng tên: hỏi / bỏ qua / ghi đè / đổi tên / bỏ qua nếu giống hệt |
| FR-08 | Giữ nguyên cấu trúc thư mục và thời gian sửa đổi (mtime) |
| FR-09 | Ghép đôi bằng PIN hoặc QR; lưu danh sách thiết bị tin cậy; thiết bị tin cậy có thể tự động nhận |
| FR-10 | Kết nối thủ công bằng IP:cổng hoặc quét QR khi tự tìm thất bại |
| FR-11 | Lịch sử truyền (thời gian, thiết bị, kết quả) |
| FR-12 | Công cụ đo tốc độ thô giữa 2 thiết bị ngay trong app |
| FR-13 | Cài đặt: tên thiết bị, thư mục nhận, tự động nhận, số luồng tối đa, cổng, ngôn ngữ, giao diện sáng/tối |

### 2.2 Phi chức năng

| Mã | Yêu cầu |
|---|---|
| NFR-01 | Mọi dữ liệu truyền đều được mã hóa; không có chế độ gửi rõ trong v1 |
| NFR-02 | Bộ nhớ dùng gần như cố định, không phụ thuộc kích thước dữ liệu |
| NFR-03 | UI không giật khi đang truyền (không xử lý byte dữ liệu trong tiến trình UI) |
| NFR-04 | Không mất dữ liệu khi crash: trạng thái resume được ghi bền vững |
| NFR-05 | Giao thức có version và cờ khả năng để nâng cấp về sau |
| NFR-06 | Log có cấu trúc, không chứa nội dung file, có thể xuất để chẩn đoán |

---

## 3. Kiến trúc

### 3.1 Các lớp

```
┌──────────────────────────────────────────────┐
│ Flutter UI (Win / macOS / Android / iOS)     │
│ - màn hình, trạng thái, i18n                 │
├──────────────────────────────────────────────┤
│ Cầu nối FFI (flutter_rust_bridge)            │
│ - lệnh (gọi hàm) + sự kiện (stream)          │
├──────────────────────────────────────────────┤
│ Rust core                                    │
│ - engine: chunker, scheduler, resume, hash   │
│ - net: discovery, TLS, kết nối               │
│ - proto: frame, manifest, serialize          │
│ - store: SQLite (tin cậy, lịch sử, cài đặt)  │
└──────────────────────────────────────────────┘
```

### 3.2 Phân chia trách nhiệm

| Rust core | Flutter |
|---|---|
| Toàn bộ socket, TLS, đọc/ghi đĩa, hash, nén | Hiển thị, điều hướng, nhập liệu |
| Lập lịch chunk, resume, hàng đợi | Chọn file/thư mục, xin quyền hệ điều hành |
| Discovery, ghép đôi, kho tin cậy | Hộp thoại xác nhận, thông báo |
| Phát sự kiện tiến độ (nhẹ, giới hạn tần suất) | Chỉ nhận và vẽ sự kiện |

**Quy tắc bất biến:** Flutter không bao giờ đọc hay ghi byte dữ liệu file. Chỉ có đường dẫn (hoặc file descriptor trên mobile) đi qua FFI.

### 3.3 Cấu trúc repo

```
xfer/
├─ core/                       # Cargo workspace
│  ├─ Cargo.toml
│  └─ crates/
│     ├─ xfer-proto/           # frame, manifest, mã hóa/giải mã
│     ├─ xfer-net/             # discovery, TLS, quản lý kết nối
│     ├─ xfer-engine/          # chunker, scheduler, resume, hash, I/O
│     ├─ xfer-store/           # SQLite: thiết bị tin cậy, lịch sử, cài đặt
│     ├─ xfer-api/             # API công khai cho FFI
│     └─ xfer-cli/             # CLI gửi/nhận để kiểm thử và benchmark
├─ app/                        # Flutter
│  ├─ lib/
│  │  ├─ features/             # home, send, incoming, transfers, devices, history, settings
│  │  ├─ bridge/               # mã sinh tự động từ flutter_rust_bridge
│  │  └─ core/                 # theme, i18n, router
│  └─ (android, ios, macos, windows)
├─ tools/
│  ├─ bench/                   # kịch bản sinh dữ liệu và chạy đo
│  └─ fuzz/                    # fuzz target cho parser frame
├─ docs/
│  ├─ protocol.md              # đặc tả giao thức (nguồn sự thật)
│  └─ benchmarks.md            # kết quả đo theo từng mốc
└─ ci/
```

### 3.4 Công nghệ và thư viện

| Mục đích | Lựa chọn |
|---|---|
| Async runtime | `tokio` |
| TLS | `rustls`, `tokio-rustls`; tạo chứng chỉ bằng `rcgen` |
| Khám phá thiết bị | `mdns-sd` + UDP multicast dự phòng |
| Hash | `blake3` |
| Serialize khung điều khiển | `postcard` (nhị phân gọn) |
| Nén tùy chọn | `zstd` |
| Lưu trữ | `rusqlite` (bundled) |
| Log | `tracing`, `tracing-appender` |
| Kiểm thử | `proptest`, `cargo-fuzz`, `criterion` |
| Cầu nối | `flutter_rust_bridge` v2 |
| Build Rust trong Flutter | `cargokit` (plugin build tự động) |
| Quản lý trạng thái Flutter | `riverpod` |
| Kéo-thả desktop | `desktop_drop` |
| Chọn file | `file_picker` |
| Quét/hiển thị QR | `mobile_scanner`, `qr_flutter` |

Target biên dịch Rust: `x86_64-pc-windows-msvc`, `aarch64-apple-darwin`, `x86_64-apple-darwin`, `aarch64-linux-android`, `armv7-linux-androideabi`, `x86_64-linux-android`, `aarch64-apple-ios`, `aarch64-apple-ios-sim`.

---

## 4. Đặc tả giao thức

Nguồn sự thật nằm ở `docs/protocol.md`. Phần này là bản tóm tắt để thiết kế.

### 4.1 Khám phá thiết bị (Discovery)

Dùng đồng thời ba cơ chế; hợp nhất kết quả theo `device_id`.

| Cơ chế | Chi tiết |
|---|---|
| mDNS | Dịch vụ `_xfer._tcp.local.`; TXT gồm `id`, `name`, `type` (desktop/mobile), `ver`, `port`, `fp` (8 ký tự đầu của fingerprint) |
| UDP multicast | Nhóm trong dải `239.255.0.0/16`, cổng cố định; gói announce nhị phân cùng nội dung TXT; announce mỗi 2 giây trong 10 giây đầu, sau đó mỗi 30 giây; hết hạn sau 90 giây không thấy |
| Thủ công | Nhập `IP:cổng` hoặc quét QR chứa `ip`, `port`, `fp`, `token` dùng một lần |

Quy tắc:

- Cổng TCP mặc định chọn trong dải cao (ví dụ 47200); nếu bận thì thử cổng kế tiếp, ghi lại cổng thực tế vào announce.
- Phát hiện nhiều giao diện mạng (WiFi + Ethernet); announce trên tất cả giao diện đang hoạt động.
- Một thiết bị xuất hiện qua nhiều đường chỉ hiện một lần.

### 4.2 Danh tính và ghép đôi

**Danh tính thiết bị**

- Lần chạy đầu: sinh cặp khóa Ed25519, tạo chứng chỉ tự ký, lưu an toàn (Keychain / Keystore / DPAPI khi có thể, nếu không thì file trong thư mục dữ liệu ứng dụng với quyền hạn chế).
- `fingerprint` = SHA-256 của chứng chỉ DER. `device_id` = 16 byte đầu của fingerprint.
- Mã xác thực ngắn (SAS) hiển thị cho người dùng: 6 chữ số suy ra từ hash của hai fingerprint (cả hai phía thấy cùng mã).

**Ghép đôi lần đầu**

1. Bên nhận hiển thị PIN 6 số hoặc QR (chứa `ip`, `port`, `fp`, `token`).
2. Bên gửi nhập PIN hoặc quét QR.
3. Kết nối TLS tương hỗ (mutual TLS); hai bên so khớp SAS và xác nhận.
4. Lưu fingerprint của nhau vào kho tin cậy.

**Chế độ một lần (chưa ghép đôi)**

- Người nhận thấy hộp thoại kèm SAS; chỉ cần chấp nhận cho phiên đó, không lưu tin cậy trừ khi chọn "Tin cậy thiết bị này".

**Thiết bị tin cậy**

- Fingerprint khớp kho tin cậy: bỏ qua bước SAS; tùy cài đặt có thể tự động nhận.
- Fingerprint đổi so với bản đã lưu: chặn và cảnh báo.

### 4.3 Kết nối

Mỗi phiên gồm **1 kết nối điều khiển** và **N kết nối dữ liệu**.

```
Gửi                                     Nhận
 │── control: TLS connect ────────────▶ │
 │── HELLO (version, caps, device) ───▶ │
 │◀─ HELLO_ACK ─────────────────────── │
 │── OFFER (tóm tắt) ────────────────▶ │  ← hiện hộp thoại xác nhận
 │◀─ ACCEPT (session_token, save_to) ── │
 │── data[1..N]: TLS connect ─────────▶ │
 │── DATA_HELLO (session_token) ──────▶ │
 │── MANIFEST_PAGE ... (control) ─────▶ │  ← song song với dữ liệu
 │── CHUNK ... (data) ────────────────▶ │
 │◀─ CHUNK_ACK ... (data, ngược lại) ── │
 │── FILE_DONE ... (control) ─────────▶ │
 │── SESSION_DONE ────────────────────▶ │
 │◀─ SESSION_RESULT ─────────────────── │
```

- TLS 1.3, xác thực hai chiều, kiểm tra fingerprint bằng bộ xác minh tùy chỉnh (không dùng chuỗi CA).
- Thứ tự cipher: AES-256-GCM khi phần cứng hỗ trợ AES, ngược lại ChaCha20-Poly1305.
- Kết nối dữ liệu chỉ được chấp nhận nếu `session_token` hợp lệ.
- Heartbeat `PING`/`PONG` trên kết nối điều khiển mỗi 5 giây; quá 15 giây không phản hồi thì coi là mất kết nối.
- Tự kết nối lại với backoff lũy thừa (1s, 2s, 4s … tối đa 30s) trong 5 phút; quá hạn thì chuyển phiên sang trạng thái `Paused` và lưu trạng thái resume.

### 4.4 Khung dữ liệu (frame)

Mọi dữ liệu trên kết nối dữ liệu là chuỗi frame nhị phân, little-endian.

```
Header (20 byte)
┌──────┬───────┬──────────┬──────────┬──────────┬─────────────┐
│ type │ flags │ reserved │ file_id  │ offset   │ payload_len │
│  u8  │  u8   │   u16    │   u32    │   u64    │     u32     │
└──────┴───────┴──────────┴──────────┴──────────┴─────────────┘
Payload (payload_len byte)
```

| type | Tên | Kênh | Mô tả |
|---|---|---|---|
| 0x01 | HELLO / HELLO_ACK | control | Version, cờ khả năng, thông tin thiết bị |
| 0x02 | OFFER / ACCEPT / REJECT | control | Đề nghị gửi, chấp nhận (kèm token, thư mục lưu), từ chối |
| 0x03 | MANIFEST_PAGE | control | Một trang danh sách file (tối đa 10.000 mục, nén zstd) |
| 0x04 | CHUNK | data | Một chunk của file; payload = dữ liệu + 32 byte hash BLAKE3 ở cuối |
| 0x05 | BATCH | data | Gói nhiều file nhỏ (xem 4.8) |
| 0x06 | CHUNK_ACK | data (ngược) | Xác nhận gộp nhiều chunk (mỗi 8 chunk hoặc 250 ms) |
| 0x07 | FILE_DONE | control | `file_id`, `file_digest` (xem 4.6) |
| 0x08 | RESUME_QUERY / RESUME_STATE | control | Hỏi và trả bitmap chunk đã có |
| 0x09 | PAUSE / RESUME | control | Tạm dừng/tiếp tục phiên |
| 0x0A | CANCEL | control | Hủy phiên |
| 0x0B | ERROR | control | Mã lỗi + mô tả ngắn |
| 0x0C | PING / PONG | control | Heartbeat |
| 0x0D | SESSION_DONE / SESSION_RESULT | control | Kết thúc và báo cáo tổng hợp |

Quy tắc phân tích frame (bắt buộc để chống tấn công):

- `payload_len` tối đa 16 MiB + 64 byte; vượt thì ngắt kết nối.
- Từ chối `type` lạ ở version hiện tại; bỏ qua `flags` lạ nếu bit đó không nằm trong cờ khả năng đã thỏa thuận.
- Parser không cấp phát bộ nhớ trước khi kiểm tra giới hạn.

### 4.5 Offer và Manifest

**Offer** (nhẹ, gửi ngay): tên phiên, số mục ước tính (nếu biết), tổng dung lượng ước tính (nếu biết), cờ "đang quét".

**Manifest** truyền theo trang, chạy song song với dữ liệu để thư mục khổng lồ không phải chờ quét xong:

1. Bên gửi bắt đầu quét thư mục và đẩy từng trang manifest ngay khi có.
2. Bên nhận chấp nhận dựa trên tóm tắt, rồi nhận manifest và dữ liệu cùng lúc.
3. Tổng số file và dung lượng trên giao diện cập nhật dần (hiển thị "đang quét…" tới khi bên gửi báo xong).

Mỗi mục manifest:

| Trường | Kiểu | Ghi chú |
|---|---|---|
| `file_id` | u32 | Tăng dần trong phiên |
| `rel_path` | chuỗi UTF-8 | Chuẩn hóa NFC, phân tách bằng `/`, không bắt đầu bằng `/` |
| `kind` | enum | `file`, `dir` (symlink bị bỏ qua trong v1) |
| `size` | u64 | Byte |
| `mtime` | i64 | Giây Unix |
| `chunk_size` | u32 | 0 nếu thuộc batch |
| `batch_id` | u32 | 0 nếu không thuộc batch |

Giới hạn chống lạm dụng (bên nhận kiểm tra): tối đa 5.000.000 mục/phiên, `rel_path` tối đa 1.024 byte, độ sâu tối đa 64 cấp.

### 4.6 Chunk và lập lịch

**Kích thước chunk**

| Loại | Kích thước |
|---|---|
| File ≥ 64 MiB (desktop) | 4 MiB |
| File ≥ 64 MiB (mobile) | 2 MiB |
| File < 64 MiB | Một chunk duy nhất bằng kích thước file |
| File < 256 KiB | Đưa vào batch |

**Lập lịch (bên gửi)**

- Danh sách việc (work queue) gồm các mục `(file_id, chunk_index)` hoặc `batch_id`.
- N kết nối dữ liệu cùng lấy việc từ hàng đợi; không cần đúng thứ tự giữa các chunk.
- Mỗi kết nối có giới hạn dữ liệu đang bay (in-flight) tối đa `2 × chunk_size`; chưa nhận ACK thì không gửi thêm quá giới hạn.
- Chunk chưa ACK khi kết nối rớt được đưa trở lại hàng đợi.

**Số luồng thích ứng**

- Bắt đầu 2 luồng; đo throughput mỗi 2 giây.
- Throughput tăng ≥ 10% khi thêm luồng: thêm luồng, tối đa 8 (desktop) hoặc 4 (mobile).
- Throughput giảm hoặc không đổi: giữ hoặc bớt 1 luồng.
- Người dùng có thể cố định số luồng trong cài đặt.

**Toàn vẹn**

- Mỗi chunk kèm hash BLAKE3 (32 byte); bên nhận kiểm tra trước khi ghi; sai thì yêu cầu gửi lại chunk đó.
- `file_digest` = BLAKE3 của chuỗi nối các hash chunk theo thứ tự `chunk_index`. Bên gửi tính khi có đủ hash, gửi trong `FILE_DONE`; bên nhận tự tính và so sánh.

### 4.7 Resume

**Trạng thái bền vững (bên nhận)**

- File dữ liệu tạm: `<tên>.xfer-part`.
- File trạng thái: `<tên>.xfer-state` chứa `session_id`, hash manifest, kích thước, kích thước chunk, bitmap chunk đã ghi và đã xác minh.
- Ghi trạng thái xuống đĩa mỗi 1 giây hoặc mỗi 32 chunk (cái nào đến trước) và khi tạm dừng/đóng.

**Quy trình**

1. Kết nối lại: bên gửi gửi `RESUME_QUERY(session_id)`.
2. Bên nhận trả `RESUME_STATE` (bitmap theo file).
3. Bên gửi đưa các chunk còn thiếu vào hàng đợi.
4. Tùy chọn "xác minh khi resume": đọc lại và kiểm tra hash của 16 chunk cuối mỗi file trước khi tin bitmap.

**Khi xong file:** kiểm tra `file_digest`, đặt `mtime`, đổi tên `.xfer-part` thành tên thật, xóa file trạng thái.

**Resume sau khi tắt app:** danh sách phiên dở dang hiện trong "Lịch sử"; chọn "Tiếp tục", bên gửi và bên nhận cùng mở lại phiên với `session_id` cũ.

### 4.8 File nhỏ hàng loạt (Batch)

- Gom các file < 256 KiB thành batch, mỗi batch ≤ 8 MiB.
- Payload batch: danh sách `(file_id, size, hash)` rồi nối nội dung các file.
- Bên nhận giải batch và ghi từng file; một ACK cho cả batch.
- Không chờ xác nhận từng file nhỏ; pipeline liên tục.

### 4.9 Nén

- Mặc định tắt trên mạng ≥ 500 Mbps (đo ở bước đo tốc độ thô khi bắt đầu phiên).
- Khi bật: nén `zstd` mức 1–3 theo từng chunk, chỉ khi phần mở rộng không thuộc nhóm đã nén (jpg, png, mp4, mkv, zip, 7z, rar, gz, xz, pdf…) và chunk đầu tiên thử nén giảm ≥ 10%.
- Cờ nén nằm trong `flags` của frame CHUNK.

### 4.10 Kiểm soát luồng và lỗi

- **Backpressure:** hàng đợi ghi bên nhận có giới hạn; đầy thì ngừng gửi ACK, bên gửi tự dừng theo giới hạn in-flight.
- **Hết dung lượng đĩa:** kiểm tra dung lượng trống trước khi chấp nhận; nếu hết giữa chừng thì tạm dừng và báo lỗi, không hỏng dữ liệu đã nhận.
- **Mã lỗi chuẩn:** `REJECTED`, `VERSION_MISMATCH`, `AUTH_FAILED`, `DISK_FULL`, `PATH_INVALID`, `LIMIT_EXCEEDED`, `HASH_MISMATCH`, `IO_ERROR`, `CANCELLED`, `TIMEOUT`.
- **Máy trạng thái phiên:** `Idle → Offered → Accepted → Transferring ⇄ Paused → Verifying → Completed`; mọi trạng thái có thể sang `Failed` hoặc `Cancelled`.

---

## 5. Engine hiệu năng

### 5.1 Bên gửi

- Đọc file bằng thread pool riêng (`spawn_blocking`), buffer 1 MiB, đọc trước (read-ahead) 2 chunk mỗi luồng.
- Tính hash BLAKE3 trên chính buffer vừa đọc, không đọc lại.
- Quét thư mục bằng luồng riêng, không chặn gửi.

### 5.2 Bên nhận

- Cấp phát trước file bằng `set_len` sau khi kiểm tra dung lượng trống.
- Ghi theo offset (`write_at` trên Unix, `seek_write` trên Windows), cho phép chunk đến sai thứ tự.
- Bộ nhớ đệm handle file (LRU, tối đa 64 handle) cho trường hợp nhiều file mở cùng lúc.
- Hàng đợi ghi có giới hạn; ghi trong thread pool riêng.
- `fsync` mặc định tắt cho dữ liệu; bật ở chế độ "an toàn" (cài đặt) khi xong mỗi file. Luôn `fsync` file trạng thái ở các mốc quan trọng (tạm dừng, đóng).

### 5.3 Mạng

- `TCP_NODELAY` bật; tăng buffer gửi/nhận socket (mục tiêu 4 MiB, điều chỉnh theo hệ điều hành).
- Một runtime `tokio` nhiều luồng; tách thread pool I/O đĩa khỏi runtime mạng.

### 5.4 Ngân sách bộ nhớ

`RAM ≈ số_luồng × 2 × chunk_size + hàng đợi ghi + bộ đệm đọc`. Ví dụ desktop: 8 × 2 × 4 MiB = 64 MiB + phần còn lại, dưới 150 MB.

### 5.5 Quy tắc đường dẫn (bên nhận, bắt buộc)

- Từ chối `..`, đường dẫn tuyệt đối, ký tự điều khiển, byte NUL.
- Chuẩn hóa tên cho Windows: thay ký tự cấm `< > : " | ? *`, tránh tên dành riêng (`CON`, `NUL`, `COM1`…), bỏ dấu chấm/khoảng trắng cuối tên.
- Dùng tiền tố đường dẫn dài (`\\?\`) trên Windows.
- Xử lý trùng tên không phân biệt hoa/thường theo chính sách trùng tên (FR-07).
- Không theo symlink; không tạo symlink.
- Thư mục lưu luôn là thư mục gốc đã chọn; mọi đường dẫn sau chuẩn hóa phải nằm bên trong.

---

## 6. Cầu nối FFI và giao diện

### 6.1 API Rust → Flutter

**Lệnh**

| Hàm | Mục đích |
|---|---|
| `start_node(config)` / `stop_node()` | Khởi động/dừng dịch vụ mạng |
| `peers_stream()` | Luồng sự kiện thiết bị xuất hiện/biến mất |
| `connect_manual(addr)` | Kết nối bằng IP hoặc nội dung QR |
| `pair_begin(peer)` / `pair_confirm(peer, sas_ok)` | Ghép đôi |
| `send(peer, items, options)` | Bắt đầu gửi, trả `session_id` |
| `respond_offer(session_id, accept, save_to, conflict_policy)` | Trả lời đề nghị |
| `pause(id)` / `resume(id)` / `cancel(id)` | Điều khiển phiên |
| `sessions_stream()` | Luồng sự kiện phiên |
| `history_list(filter)` | Lịch sử và phiên dở dang |
| `trusted_list()` / `trusted_remove(id)` | Quản lý tin cậy |
| `settings_get()` / `settings_set(patch)` | Cài đặt |
| `net_test(peer)` | Đo tốc độ thô |

**Sự kiện phiên** (giới hạn 10 lần/giây mỗi phiên): `state`, `progress {bytes_done, bytes_total, files_done, files_total, speed_bps, eta_s, scanning}`, `file_event {file_id, path, status}`, `error {code, message}`.

**Mục gửi trên mobile:** truyền `file descriptor` (Android: từ `ContentResolver.openFileDescriptor`; iOS: mở qua URL có phạm vi bảo mật) thay vì đường dẫn, vì Rust không đọc được `content://`.

### 6.2 Màn hình

| Màn hình | Nội dung |
|---|---|
| Trang chủ | Lưới thiết bị gần đó, vùng kéo-thả (desktop), nút chọn file/thư mục, nút kết nối thủ công |
| Gửi | Danh sách mục đã chọn, tổng dung lượng, thiết bị đích, tùy chọn |
| Hộp thoại nhận | Tên thiết bị, SAS, số file, dung lượng, thư mục lưu, chính sách trùng tên, Chấp nhận/Từ chối |
| Truyền | Danh sách phiên: tiến độ, tốc độ, ETA, tạm dừng/hủy; chi tiết theo file |
| Lịch sử | Phiên đã xong và dở dang (nút Tiếp tục) |
| Thiết bị | Danh sách tin cậy, đổi tên, xóa; ghép đôi mới |
| Cài đặt | Các mục FR-13 |
| Chẩn đoán | Đo tốc độ thô, xuất log, thông tin mạng |

### 6.3 Quy ước Flutter

- Quản lý trạng thái: `riverpod`; mỗi tính năng một thư mục trong `features/`.
- Đa ngôn ngữ: `vi`, `en` từ ngày đầu.
- Thông báo hệ điều hành khi có đề nghị nhận và khi xong phiên.
- Desktop: icon khay hệ thống, chạy nền để nhận khi đóng cửa sổ (tùy chọn).

---

## 7. Ràng buộc theo nền tảng

### 7.1 Windows

- Tường lửa: cài đặt tạo quy tắc inbound cho ứng dụng; nếu không thì hướng dẫn người dùng ở lần chạy đầu.
- Đường dẫn dài và tên dành riêng (xem 5.5).
- Phần mềm diệt virus có thể làm chậm ghi file mới: đo và ghi chú trong tài liệu.
- Đóng gói: MSIX hoặc trình cài đặt `.exe`, ký số.

### 7.2 macOS

- Entitlements: `network.client`, `network.server`, `files.user-selected.read-write`.
- Hardened runtime, ký và notarize khi phát hành ngoài App Store.
- Cần mô tả quyền truy cập mạng nội bộ khi dùng mDNS.
- Universal binary (arm64 + x86_64).

### 7.3 Android

- Quyền: `INTERNET`, `ACCESS_WIFI_STATE`, `CHANGE_WIFI_MULTICAST_STATE`, `POST_NOTIFICATIONS`.
- Giữ `MulticastLock` khi discovery chạy; giải phóng khi không cần.
- Truyền dài chạy trong **Foreground Service** có thông báo thường trực; khai báo loại service phù hợp và kiểm tra giới hạn thời gian của loại đó trên Android bản mới.
- Lưu file: dùng MediaStore hoặc cây thư mục do người dùng chọn qua SAF; truyền file descriptor cho Rust.
- Tắt tối ưu pin cho ứng dụng khi truyền dài (hướng dẫn người dùng).
- Biên dịch Rust bằng `cargo-ndk` cho ba kiến trúc.

### 7.4 iOS

- Info.plist: `NSLocalNetworkUsageDescription` và `NSBonjourServices` (`_xfer._tcp`).
- Ứng dụng bị tạm dừng khi vào nền: khi đang truyền, bật `isIdleTimerDisabled`, xin thời gian nền ngắn (`beginBackgroundTask`) để lưu trạng thái resume; thông báo cho người dùng giữ app ở màn hình.
- Chọn file: `UIDocumentPicker` (mở bằng URL có phạm vi bảo mật), ảnh/video qua bộ chọn ảnh; xuất bản gốc ra file tạm nếu cần.
- Kiểm thử `mdns-sd` trên iOS; nếu không ổn định thì dùng khám phá gốc của hệ điều hành qua platform channel, giữ nguyên phần truyền bằng Rust.
- Biên dịch Rust thành xcframework cho thiết bị và simulator.

### 7.5 Bảng quyền và giới hạn cần kiểm thử

| Nền tảng | Kiểm thử bắt buộc |
|---|---|
| Windows | Tường lửa lần đầu; đường dẫn > 260 ký tự; tên dành riêng |
| macOS | Hộp thoại quyền mạng nội bộ; sandbox; notarization |
| Android | Khóa màn hình giữa chừng; đổi WiFi/di động; Doze; SAF thư mục lớn |
| iOS | Khóa màn hình; vào nền 30+ giây; từ chối quyền mạng nội bộ |
| Mạng | WiFi cô lập client (AP isolation); khác subnet; VPN bật; nhiều giao diện |

---

## 8. Bảo mật

### 8.1 Mô hình đe dọa (kẻ tấn công trong cùng LAN)

| Mối đe dọa | Biện pháp |
|---|---|
| Nghe lén | TLS 1.3 cho mọi kết nối |
| Giả mạo thiết bị (MITM) | Mutual TLS, ghim fingerprint, so khớp SAS khi ghép đôi |
| Thiết bị giả tên | Hiển thị fingerprint/SAS bên cạnh tên; cảnh báo khi fingerprint đổi |
| Gửi file độc hại ra ngoài thư mục | Quy tắc đường dẫn (5.5), thư mục lưu cố định |
| Làm đầy đĩa / manifest khổng lồ | Giới hạn manifest, kiểm tra dung lượng trước, hạn mức mỗi phiên |
| Tấn công từ chối dịch vụ | Giới hạn số kết nối chưa xác thực, giới hạn tốc độ handshake, giới hạn kích thước frame |
| Spam đề nghị | Giới hạn số đề nghị chờ xử lý mỗi thiết bị; chặn thiết bị |
| Lộ khóa riêng | Lưu trong kho khóa hệ điều hành khi có thể |

### 8.2 Nguyên tắc

- Mặc định phải xác nhận thủ công; tự động nhận chỉ áp dụng cho thiết bị tin cậy và có thể tắt.
- Không tự mở file đã nhận.
- Log không chứa nội dung file; đường dẫn trong log có thể rút gọn.
- Kiểm thử fuzz parser frame và parser manifest trước mỗi bản phát hành.

---

## 9. Kiểm thử và benchmark

### 9.1 Các tầng kiểm thử

| Tầng | Công cụ | Phạm vi |
|---|---|---|
| Unit | `cargo test` | Frame encode/decode, bitmap, chuẩn hóa đường dẫn, máy trạng thái |
| Property | `proptest` | Lập lịch chunk (mọi thứ tự đến đều ra file đúng), resume |
| Fuzz | `cargo-fuzz` | Parser frame, parser manifest |
| Tích hợp | Loopback + hai tiến trình | Gửi/nhận đầy đủ, hủy, resume, lỗi giả lập |
| Mạng xấu | Giả lập mất gói/trễ (Linux `netem`) | Rớt kết nối, trễ cao, mất gói 1–5% |
| Soak | 24 giờ liên tục | Rò rỉ bộ nhớ/handle, độ ổn định |
| Thiết bị thật | Ma trận bên dưới | Mọi cặp nền tảng |
| UI | `flutter test`, integration test | Luồng chính |

### 9.2 Kịch bản benchmark

| Mã | Dữ liệu |
|---|---|
| B1 | 1 file 10 GB |
| B2 | 1 file 100 GB |
| B3 | 100.000 file × 4 KB |
| B4 | 10.000 file × 1 MB |
| B5 | Hỗn hợp: 20 GB gồm 50.000 file kích thước ngẫu nhiên |
| B6 | Phiên bị ngắt 3 lần ở các thời điểm ngẫu nhiên rồi resume |

Ma trận thiết bị (mỗi kịch bản): Windows ↔ Windows (Ethernet), Windows ↔ macOS (WiFi 5 GHz), Android ↔ Windows, iOS ↔ macOS, Android ↔ iOS.

Chỉ số ghi lại: throughput (MB/s) và % so với băng thông TCP thô, CPU %, RAM đỉnh, thời gian tới byte đầu tiên, số chunk gửi lại, mức tiêu hao pin (mobile).

Kết quả ghi vào `docs/benchmarks.md` sau mỗi mốc để thấy xu hướng.

### 9.3 Đo băng thông TCP thô

- Công cụ đo riêng có sẵn trong `xfer-cli` (`xfer-cli nettest`) và trong app (FR-12): gửi dữ liệu ngẫu nhiên qua 1 và qua N kết nối TCP trong 10 giây, báo MB/s.
- Mọi KPI phần trăm đều tính trên số đo này, đo ngay trước mỗi lần benchmark.

---

## 10. Lộ trình theo mốc

Ước lượng cho 1 người làm toàn thời gian; nhân đôi nếu làm bán thời gian.

### M0 – Nền móng và đo chuẩn (1 tuần)

- Dựng Cargo workspace, CI build trên Windows/macOS/Linux, định dạng và lint.
- Viết `nettest` (đo băng thông TCP thô) và kịch bản sinh dữ liệu B1–B6.
- Chạy đo ban đầu trên các cặp máy sẵn có, ghi `docs/benchmarks.md`.
- **Hoàn thành khi:** có bảng số liệu băng thông thô và ngưỡng KPI đã hiệu chỉnh.

### M1 – Truyền một file, một luồng (2 tuần)

- `xfer-proto`: frame, mã hóa/giải mã, đặc tả `docs/protocol.md` bản nháp.
- TLS tương hỗ với chứng chỉ tự ký, ghim fingerprint (khóa cấu hình tay).
- CLI: `send <addr> <file>` và `receive`.
- **Hoàn thành khi:** gửi 10 GB đúng hash giữa hai máy; RAM đỉnh < 100 MB.

### M2 – Đa luồng, chunk, hash, backpressure (2 tuần)

- Kết nối điều khiển + N kết nối dữ liệu, `session_token`.
- Chunker, hàng đợi việc, ACK gộp, giới hạn in-flight, hash theo chunk, `file_digest`.
- Số luồng thích ứng.
- **Hoàn thành khi:** B1 và B2 đạt ≥ 90% băng thông thô trên cặp desktop.

### M3 – Thư mục, manifest, file nhỏ (2 tuần)

- Quét thư mục song song, manifest theo trang, pipeline manifest + dữ liệu.
- Batch file nhỏ, quy tắc đường dẫn, chính sách trùng tên, giữ mtime.
- Giới hạn chống lạm dụng, kiểm tra dung lượng trống.
- **Hoàn thành khi:** B3, B4, B5 đạt KPI; thư mục 1 triệu file không làm RAM vượt ngân sách.

### M4 – Resume, hủy, lỗi (1,5 tuần)

- File trạng thái bền vững, `RESUME_QUERY/STATE`, xác minh khi resume.
- Tạm dừng/tiếp tục/hủy; mã lỗi chuẩn; kết nối lại tự động.
- Test mạng xấu và test ngắt kết nối ngẫu nhiên.
- **Hoàn thành khi:** B6 đạt, không hỏng dữ liệu, không gửi lại quá mức cho phép trong KPI.

### M5 – Discovery, ghép đôi, kho tin cậy (2 tuần)

- mDNS + multicast + thủ công/QR; hợp nhất theo `device_id`.
- Danh tính thiết bị, SAS, PIN/QR, kho tin cậy SQLite, cảnh báo đổi fingerprint.
- **Hoàn thành khi:** hai máy tự thấy nhau và ghép đôi được; từ chối đúng khi fingerprint lạ; hoạt động khi chỉ nhập IP.

### M6 – Giao diện Flutter trên desktop (3 tuần)

- `flutter_rust_bridge` + `cargokit`; toàn bộ API mục 6.1.
- Các màn hình mục 6.2, i18n vi/en, thông báo, khay hệ thống.
- **Hoàn thành khi:** thực hiện đầy đủ FR-01 → FR-13 trên Windows và macOS; UI không giật khi truyền B2.

### M7 – Android (3 tuần)

- Biên dịch Rust, Foreground Service, MulticastLock, SAF/MediaStore, truyền file descriptor.
- Tối ưu tham số mobile (chunk, số luồng), kiểm thử pin và khóa màn hình.
- **Hoàn thành khi:** Android ↔ Windows/macOS đạt ≥ 80% băng thông thô; phiên dài không bị hệ điều hành dừng.

### M8 – iOS (3–4 tuần) — tạm hoãn

- xcframework, quyền mạng nội bộ, discovery (gốc nếu cần), URL có phạm vi bảo mật, chọn ảnh/video.
- Xử lý vào nền: giữ màn hình, lưu trạng thái, resume.
- **Hoàn thành khi:** iOS ↔ macOS/Android đạt KPI mobile; vào nền rồi quay lại tiếp tục đúng.

> **Tạm hoãn vì thiếu phần cứng:** hiện chưa có Mac/iPhone để build và kiểm thử.
> Không đánh dấu M8 hoàn thành dựa trên suy đoán; tiếp tục khi có thiết bị.

### M9 – Tối ưu và độ bền (2 tuần)

- Profiling (CPU, I/O, cấp phát), tinh chỉnh tham số theo số liệu M2–M8.
- Fuzz parser, soak test 24 giờ, rà soát bảo mật theo mục 8.
- **Hoàn thành khi:** tất cả KPI mục 1.4 đạt; soak 24 giờ không rò rỉ; fuzz không phát hiện crash.

> **Trạng thái M9 (2026-12-03):** đã có fuzz target (`core/fuzz`), property test
> chạy trên Windows, soak harness, timeout handshake và `docs/security-review.md`;
> số đo loopback nằm trong `docs/benchmarks.md`. Còn thiếu: KPI LAN thật (chưa có
> hai máy), soak 24 giờ đầy đủ, `netem`, keystore hệ điều hành (mục 4 của báo cáo
> bảo mật). B3 đã đo đủ 100.000 × 4 KB: 940 file/s, thấp hơn KPI 3.000; trần tạo
> file thô cùng máy chỉ 1.210 file/s (NTFS + Defender), nên KPI cần máy/ổ khác
> hoặc tắt quét trực tuyến khi đo, không phải tối ưu thêm trong mã.

### M10 – Đóng gói và phát hành beta (2 tuần)

- Trình cài đặt Windows, ký và notarize macOS, bản Android (APK/AAB), TestFlight cho iOS.
- Tài liệu người dùng, trang chẩn đoán, quy trình báo lỗi.
- **Hoàn thành khi:** bản beta cài được trên cả bốn nền tảng và qua kịch bản kiểm thử chấp nhận.

**Tổng ước lượng:** khoảng 24–26 tuần toàn thời gian.

### Giai đoạn mở rộng (sau v1)

| Hạng mục | Mô tả |
|---|---|
| Gửi 1→N chia sẻ chunk | Người gửi đẩy mỗi chunk một lần; các máy nhận chuyển tiếp chunk cho nhau để giảm tải cho người gửi |
| Chế độ hotspot / Wi-Fi Direct | Truyền khi không có router |
| QUIC | Thử nghiệm làm transport thay thế, đo so với TCP đa luồng |
| Share extension / context menu | Gửi trực tiếp từ menu chia sẻ hệ điều hành |
| Truyền ngoài LAN | Relay hoặc kết nối xuyên NAT |

---

## 11. Rủi ro và phương án

| Rủi ro | Mức | Phương án |
|---|---|---|
| Băng thông WiFi là trần, app không thể nhanh hơn | Cao | Đo thô ở M0; công cụ `nettest` trong app; hướng dẫn dùng 5/6 GHz, Ethernet, hotspot |
| iOS giới hạn nền và khám phá mạng | Cao | Bắt buộc giữ app ở foreground; lưu resume; discovery gốc dự phòng; làm iOS sau cùng |
| Android dừng service dài / giới hạn lưu trữ | Trung bình | Foreground Service, hướng dẫn tắt tối ưu pin, kiểm thử trên nhiều hãng máy |
| mDNS bị chặn hoặc khác subnet | Trung bình | Multicast dự phòng, nhập IP, QR |
| Hàng triệu file nhỏ làm chậm hệ tệp | Trung bình | Batch, pipeline manifest, giới hạn handle, đo file/giây riêng |
| Khác biệt hệ tệp (tên, hoa/thường, Unicode) | Trung bình | Chuẩn hóa NFC, quy tắc đường dẫn, test đa nền tảng sớm từ M3 |
| Lỗi FFI/build đa nền tảng làm chậm tiến độ | Trung bình | Dựng CI build đủ target từ M0; tích hợp Flutter sớm (spike ở M2) |
| Phạm vi phình to | Trung bình | Giữ ngoài phạm vi v1 (mục 1.3); mọi tính năng mới qua tiêu chí KPI |
| Mã hóa tốn CPU trên thiết bị yếu | Thấp | Ưu tiên AES khi có phần cứng, ChaCha20 khi không; đo ở M7/M8 |

---

## 12. Quy trình phát triển

- Nhánh `main` luôn build và qua test; làm việc trên nhánh tính năng.
- Mỗi mốc kết thúc bằng: số liệu benchmark mới trong `docs/benchmarks.md`, cập nhật `docs/protocol.md`, gắn thẻ phiên bản.
- Thay đổi giao thức phải tăng version hoặc dùng cờ khả năng; không phá tương thích ngầm.
- CI chạy: format, lint, unit/property test, build đủ target; benchmark và fuzz chạy theo lịch hoặc thủ công.

---

## 13. Việc làm ngay (tuần đầu)

1. Tạo repo và Cargo workspace theo mục 3.3.
2. Viết `xfer-cli nettest` và đo băng thông thô trên các cặp máy đang có.
3. Viết kịch bản sinh dữ liệu B1–B6.
4. Viết `docs/protocol.md` bản nháp từ mục 4 (frame, handshake).
5. Dựng CI build Windows/macOS/Linux.
6. Ghi kết quả đo đầu tiên vào `docs/benchmarks.md` và chốt lại bảng KPI.
