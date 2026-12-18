# SparkDrop — Kiến trúc

## 1. Nguyên tắc

1. **Rust sở hữu dữ liệu, Flutter sở hữu pixels.** Không có byte nội dung file nào đi qua Dart.
2. **Một nguồn sự thật cho giao thức.** `sparkdrop-proto` là bản thực thi của `docs/protocol.md`.
3. **Không chặn UI.** Mọi I/O nằm trong Rust; Dart chỉ nhận sự kiện đã giới hạn tần suất.
4. **Trạng thái bền vững trước, UI sau.** Resume ghi xuống đĩa trước khi báo "đã tạm dừng".
5. **Cấu hình qua dữ liệu, không qua `cfg` rải rác.** Khác biệt nền tảng nằm ở adapter.

## 2. Lớp

```
┌────────────────────────────────────────────────────────────┐
│ Flutter UI — Windows / macOS / Android / iOS               │
│  features/, core/theme, core/layout, core/widgets, l10n    │
├────────────────────────────────────────────────────────────┤
│ flutter_rust_bridge v2                                     │
│  commands (Dart → Rust) · streams (Rust → Dart)            │
├────────────────────────────────────────────────────────────┤
│ sparkdrop-api        public types + facade                  │
│ sparkdrop-engine     chunker · scheduler · resume · hash    │
│ sparkdrop-net        discovery · TLS · connections          │
│ sparkdrop-proto      frame · manifest · codec               │
│ sparkdrop-store      SQLite · trust · history · settings    │
│ sparkdrop-node       runtime · commands · snapshots         │
│ sparkdrop-bridge     cdylib · sd_call (JSON)                │
└────────────────────────────────────────────────────────────┘
```

| Crate | Trách nhiệm | Không được làm |
|---|---|---|
| `sparkdrop-proto` | Encode/decode frame, manifest, version | I/O, async, platform |
| `sparkdrop-net` | mDNS/UDP discovery, PIN/QR pairing, TLS, accept/connect, heartbeat, probe | Đọc/ghi file nội dung |
| `sparkdrop-engine` | Chunk, queue, ACK, hash, resume, path policy | Mở UI, biết widget |
| `sparkdrop-store` | Schema, migration, query | Giữ socket |
| `sparkdrop-api` | Facade cho FFI, DTO, event | Logic mạng/đĩa |
| `sparkdrop-node` | Vòng đời node, lệnh UI, snapshot JSON, lịch sử | Widget, layout |
| `sparkdrop-bridge` | Cdylib mỏng, chỉ chuyển JSON qua FRB | Logic mạng/đĩa |
| `sparkdrop-cli` | Nettest, send/receive harness | Phụ thuộc Flutter |

## 3. Luồng dữ liệu

### Gửi

```
UI chọn file/thư mục (path/fd)
  → api::send(peer, items, options)
    → engine: scan (blocking pool) → manifest pages (≤ 1.000 mục/trang)
    → scheduler: (file_id, chunk_offset) queue; file < 256 KiB vào batch
      → N data connections lấy việc từ hàng đợi chung
        → đọc chunk (4 MiB desktop / 2 MiB mobile) hoặc batch (≤ 4 MiB), hash BLAKE3
          → proto::Frame::encode → TLS write
    → CHUNK_ACK từ receiver → giải phóng in-flight (≤ 2 × chunk_size/kết nối)
  → event stream (10 Hz): progress, file_event, state
```

### Nhận

```
TLS read → proto::parse (giới hạn trước khi cấp phát)
  → MANIFEST_PAGE: kiểm tra path/giới hạn, tạo thư mục, chọn tên theo conflict policy
  → verify BLAKE3 chunk hoặc từng file trong batch
    → write_at(offset) trong blocking pool
      → journal Chunk (buffer, flush 32 bản ghi / 1 s)
      → ACK gộp (2 chunk / 250 ms; batch ACK theo file)
  → FILE_DONE: so digest, set mtime, đóng file, rename .part → final, journal FileComplete
  → SESSION_DONE: session digest, mtime thư mục, xóa journal
  → mất kết nối: flush journal, chờ kết nối lại, trả RESUME_STATE theo trang

```

### Quy tắc luồng

- Runtime `tokio` đa luồng cho mạng; `spawn_blocking` cho đĩa/hash.
- Không có `Mutex` giữ qua `.await`; dùng channel bounded.
- Event ra UI đi qua một channel có giới hạn; bỏ mẫu cũ thay vì chặn engine.
- Hủy: `CancellationToken` lan xuống mọi task; mọi task phải dọn file tạm theo chính sách.

### Gửi nhiều đích

Mỗi đích là một **phiên độc lập** trong `sparkdrop-node` (`runtime.spawn` + session
id riêng). UI gọi `send` N lần và theo dõi N mục trong `snapshot.transfers`; không
có kết nối broadcast hay chia sẻ chunk giữa các đích trong 0.1.3.

```
UI chọn 1..3 đích (desktop) / 1..2 (mobile)
  → chia ngân sách: targets ≤ 1 ? maxThreads
                    : max(1, min(8, maxThreads ~/ targets))
  → Future.wait(send(peer_i, items, options{max_threads: share_i}))
  → mỗi phiên có pause/resume/cancel riêng
  → lỗi một đích không hủy các phiên còn lại
```

- File được scan/hash riêng cho từng phiên ở phía gửi; có thể tối ưu chia sẻ
  manifest sau này nhưng không thay đổi giao thức.
- `sparkdrop-node` đã hỗ trợ nhiều phiên đồng thời từ trước; 0.1.3 chỉ mở UI và
  đặt giới hạn theo nền tảng.

### Discovery và ghép đôi

```
discovery::DiscoverySession
  ├─ UDP multicast 239.255.42.42:47201 ─┐
  ├─ mDNS _sparkdrop._tcp.local. ─────────┤→ bảng hợp nhất theo device_id (online 5 s, TTL 20 s)
  └─ nhập tay host:port ─────────────────┘
        → CLI/UI chọn peer
          → pair_listen / pair_connect (mutual TLS riêng)
            → PAIR_REQUEST (PIN hoặc token QR)
              → trust store: Unknown / Trusted / Changed
                → SAS 6 số, xác nhận hai phía
                  → upsert trusted_devices
```

- `sparkdrop-net` không phụ thuộc SQLite: pairing nhận callback `TrustLookup`, CLI/API
  ánh xạ `TrustVerdict` sang `PairTrust`.
- Discovery chỉ gợi ý địa chỉ và fingerprint; quyết định tin cậy nằm ở SAS + trust store.
- Gửi một lần: peer đang online nhưng chưa ghép đôi vẫn dùng được; TLS ghim vào
  fingerprint discovery và bên nhận quyết định qua hộp thoại OFFER. Chỉ thiết bị
  đã ghép đôi mới có thể bật `auto_accept`. Trò chuyện vẫn yêu cầu ghép đôi.
- Khi lưu kết quả ghép đôi, node lấy địa chỉ từ dòng discovery đang online (nếu
  có), giữ `paired_at`/`auto_accept` cũ, đánh dấu dòng live là trusted và làm
  mới bảng peer ngay trong cùng bước tuần tự hoá với tick discovery; dòng offline
  không ghi đè địa chỉ đã nhớ trong trust store.
- Hộp thoại ghép đôi luôn cho đổi giữa **Máy này hiện mã** (QR + mã 6 số) và
  **Nhập mã máy kia** (quét QR, chọn thiết bị gần đây hoặc nhập địa chỉ + mã),
  nên không cần biết trước máy nào quét máy nào. Mobile quét QR bằng
  `mobile_scanner`; desktop dán liên kết `sparkdrop://pair?...`.
- Announce phát trên mọi interface IPv4 (mỗi 1 s trong 10 s đầu, sau đó mỗi
  2 s); bản ghi trùng `device_id` chỉ hiện một lần. Node đánh dấu online theo
  thời điểm announce thật (`last_seen` không bị làm mới theo nhịp tick): nghe
  trong 5 s gần nhất là online; im lặng từ 3 s thì node tự mở một probe TLS
  mutual ghim fingerprint tới địa chỉ của peer và kiểm tra `PING`/`PONG` để xác
  nhận đúng thiết bị còn sống (mất gói multicast không còn làm peer nhảy
  offline; IP cũ bị máy khác chiếm sẽ trượt fingerprint), và chỉ chuyển offline
  khi quá 8 s không có bằng chứng sống hoặc probe thất bại. Bản ghi discovery
  cũ hơn thời điểm probe thất bại bị bỏ qua để không làm peer “sống lại”.
  Snapshot cũng tự áp ngưỡng 8 s nên không thể kẹt trạng thái online nếu vòng
  discovery đứng. `last_seen` của thiết bị đã ghép đôi được ghi vào trust store
  (tối đa mỗi 30 s và khi chuyển offline) để "thấy lần cuối" đúng sau khi khởi
  động lại.
- Bảng discovery giữ mọi địa chỉ nguồn của một `device_id`; `PeerView.addresses[]`
  dedup theo `host:port` rồi ghép với `LocalLink` cùng subnet thành
  `RouteCandidate` (USB, hotspot, Wi-Fi Direct, Wi-Fi/Ethernet). Đường mới nhất
  và ưu tiên cold-start đứng đầu, vẫn giữ `address` cho client cũ.
- Khi discovery im lặng (USB, hotspot, Wi-Fi Direct), node thử các địa chỉ đã lưu
  trong `trusted_devices.addresses`. Send và probe đi lần lượt qua route set;
  lỗi TLS/pinning dừng failover thay vì che mất sai lệch danh tính. Khi thiết bị
  chuyển offline hoặc đổi địa chỉ chính, học tuyến đo được của địa chỉ cũ bị
  quên (`RouteBook::forget`) để đường mới thắng; gửi tới thiết bị đã ghép đang
  online chỉ dùng địa chỉ live, còn offline báo rõ thay vì thử đường đã nhớ.

### Link provider và chọn đường

```
if_addrs ─→ link::local_links() ─┐
                                  ├→ RouteCandidate{peer, local_ip, kind, source}
discovery addresses ──────────────┘
        → RouteBook (SQLite pin + đo tạm thời)
          ├─ score = 0,55 tốc độ + 0,30 ổn định + 0,10 RTT + 0,05 prior loại link
          ├─ nhãn: recommended / fastest / most_stable
          ├─ route lỗi → cooling 30 s, vẫn giữ làm phương án cuối
          └─ probe 1 MiB khi route mới hoặc số đo cũ
```

- Chỉ 6 loại link: Wi-Fi LAN, Ethernet, USB tethering, hotspot, Wi-Fi Direct
  (Android ↔ Android) và IP/QR thủ công. Không có Bluetooth PAN, NAN, NFC, relay
  hay Wi-Fi Direct trên Windows.
- Mọi đường dùng chung TLS 1.3 mutual + fingerprint pinning. Wi-Fi Direct/hotspot
  không được tin mặc định; ghép mới vẫn qua PIN/SAS.
- Dart chỉ hiển thị metadata (SSID, băng tần, kênh, link rate) do shell Android
  hoặc Windows báo; Rust vẫn quyết định interface nào tồn tại và route nào thắng.
- `route_set` lưu `route_auto_select` toàn cục và `route_pin:<peer>` theo thiết bị.
- Không đổi wire protocol: `kind` chỉ là field tùy chọn trong QR bootstrap và
  `status.links`, `addresses[]`, `recommendation` là field JSON/FFI.

## 4. FFI

- `flutter_rust_bridge` v2, code sinh trong `app/lib/src/rust/` (không sửa tay).
- Bề mặt bridge tối thiểu: `sd_call(cmd: String) -> String`, `sd_version`,
  `sd_protocol_version`, `sd_pick_paths`, `sd_open_path`; Dart trao đổi JSON với
  `sparkdrop-node` và poll snapshot 500 ms.
- Lệnh trả về nhanh; việc dài (gửi/nhận/probe) chạy trong task của node và tiến
  trình được đọc từ snapshot. Lệnh điều khiển phiên (`pause`/`resume`/`cancel`)
  gửi qua kênh riêng, không chờ engine.
- Kiểu qua biên: `String`/JSON cho metadata nhỏ; nội dung file không bao giờ qua
  FRB — Rust nhận path và tự mở file.
- Hộp thoại chọn file/thư mục và "mở đường dẫn" nằm trong Rust (`rfd`) để tránh
  plugin symlink trên Windows; tray/thông báo do runner nền tảng đảm nhận.
- Lỗi trả về dạng `{ "ok": false, "error": "..." }`; không panic qua FFI.

## 5. Đa nền tảng

| Nền tảng | Rust target | Ghi chú |
|---|---|---|
| Windows | `x86_64-pc-windows-msvc` | MSIX/exe, ký số |
| macOS | `aarch64-apple-darwin`, `x86_64-apple-darwin` | universal `.app`, dylib cạnh executable, chưa notarize |
| Android | `aarch64-linux-android`, `armv7-linux-androideabi`, `x86_64-linux-android` | `cargo-ndk` |
| iOS | `aarch64-apple-ios`, `aarch64-apple-ios-sim`, `x86_64-apple-ios` | staticlib `-force_load`, `ExternalLibrary.process()` |

Adapter nền tảng: key store, app-data path, tray/notification, multicast lock, foreground service. Phần lõi không biết những thứ này.

M6 desktop dùng tích hợp native thay cho plugin để tránh yêu cầu bật Windows Developer Mode:

| Nền tảng | Tray / menu bar | Thông báo | Kéo-thả |
|---|---|---|---|
| Windows | `Shell_NotifyIconW` trong runner C++ | balloon qua tray icon, `NIIF_USER`/`NIIF_WARNING`, tôn trọng quiet time | `WM_DROPFILES` → `sparkdrop/desktop` → `/send` |
| Android | foreground service | 3 kênh: offers (HIGH), results (DEFAULT), transfers (LOW); bấm mở đúng route | SAF picker |
| macOS | chưa có (mở rộng runner Swift ở M8) | `osascript display notification` | chưa có |
| Linux | chưa có | `notify-send` | chưa có |

`NotificationService` (Dart) là nơi duy nhất quyết định có gửi thông báo ngoài
app hay không: bật tổng, lời mời nhận, hoàn tất/lỗi, chỉ khi chạy nền, và chống
trùng theo `session_id`/sự kiện. Nó không thay thế `SparkNotice` trong app; hai
lớp độc lập để UI vẫn báo trạng thái khi thông báo hệ thống bị tắt.

Hộp thoại chọn file/thư mục và "mở đường dẫn" nằm trong Rust (`rfd`), nên không phụ thuộc plugin ở mọi nền tảng desktop.

## 6. Ngân sách hiệu năng

| Hạng mục | Mục tiêu |
|---|---|
| RAM desktop | < 150 MB; mobile < 100 MB |
| In-flight/luồng | ≤ 2 × chunk |
| Event UI | ≤ 10 Hz/phiên |
| Frame parser | Không cấp phát trước khi validate |
| Handle file | LRU 64 |
| fsync | Tắt cho data (mặc định), luôn bật cho state |

Công thức: `RAM ≈ threads × 2 × chunk + write_queue + read_ahead`.

## 7. Lưu trữ

- SQLite (bundled), WAL, `user_version` cho migration.
- Bảng: `trusted_devices`, `transfers`, `settings`.
- `trusted_devices` khóa theo `device_id`; fingerprint khác với bản đã lưu trả
  `Changed` và bị chặn trước khi ghép đôi. `auto_accept` chỉ có hiệu lực sau khi
  thiết bị đã tin cậy.
- Dữ liệu dở nằm cạnh file đích (`.sparkdrop-part`); trạng thái resume là journal
  append-only theo phiên trong `<thư-mục-nhận>/.sparkdrop-state/<session>.journal`,
  không trong DB. Journal có checksum từng bản ghi để bỏ qua đuôi ghi dở.
- `transfers.source_paths` (schema v2) lưu JSON các path nguồn của phiên gửi để UI
  có thể "Tiếp tục" sau khi khởi động lại; phiên nhận để `NULL`. Resume thủ công
  dùng lại `session_id` + journal ở bên nhận.
- `trusted_devices.addresses` (schema v3) lưu JSON danh sách đường gần nhất
  (`host`, `port`, `kind`, `interface`, `rtt_ms`, `mbps`). Ghi best-effort khi
  discovery thấy danh sách đổi; lỗi JSON chỉ làm mất gợi ý offline, không chặn
  ghép đôi hay gửi file.
- Log: `sparkdrop_net::diag` phát một dòng cho mỗi quyết định của tầng phiên
  (chấp nhận, resume, mất kết nối, bỏ cuộc, lỗi phía nhận). Node cài sink ghi
  `<store>/logs/sparkdrop.log` (xoay vòng 4 MiB, giữ một bản `.1`), không chứa
  nội dung file. "Xuất log" ghi snapshot JSON (trạng thái, peer, transfer,
  cảnh báo) kèm 2.000 dòng log gần nhất vào `<store>/logs/`.

## 8. Bảo mật

- TLS 1.3 mutual, fingerprint pinning; trust store là nguồn quyết định.
- Ghép đôi: PIN 6 số hoặc token QR 32 byte dùng một lần; SAS 6 số bắt buộc với
  thiết bị lạ; fingerprint đổi so với trust store bị chặn.
- Discovery (UDP/mDNS) là dữ liệu chưa xác thực: không cấp quyền, chỉ dùng địa chỉ
  và pin tạm thời.
- Path policy tập trung ở `sparkdrop-engine::paths` (M1), có unit test traversal/tên Windows.
- Giới hạn tài nguyên ở mọi biên: frame, manifest, kết nối, đề nghị.
- Không tự mở file nhận; không chạy shell; không theo symlink.
- Fuzz parser trước mỗi release; CI chạy `cargo-fuzz` theo lịch.

## 9. Kiểm thử

| Tầng | Ở đâu | Chạy khi |
|---|---|---|
| Unit | trong từng crate | mỗi PR |
| Property | `sparkdrop-engine`, `sparkdrop-proto` | mỗi PR |
| Integration loopback | `core/crates/sparkdrop-net/tests/` (M1–M5) | mỗi PR |
| Fuzz | `tools/fuzz/` | nightly |
| Benchmark | `sparkdrop-cli nettest` + B1–B6 | thủ công/theo mốc |
| UI | `app/test/`, integration_test | mỗi PR |

## 10. Quyết định đã chốt

| # | Quyết định | Lý do |
|---|---|---|
| ADR-001 | Rust core + Flutter UI qua FRB | Hiệu năng I/O, một UI cho 4 nền tảng |
| ADR-002 | TLS 1.3 mutual thay vì Noise | Thư viện trưởng thành, certificate pinning đơn giản |
| ADR-003 | `postcard` cho control frame | Nhỏ, không schema runtime, dễ fuzz |
| ADR-004 | BLAKE3 | Nhanh, song song, đủ mạnh |
| ADR-005 | Manifest theo trang | Thư mục lớn không chặn byte đầu tiên |
| ADR-006 | Journal append-only theo phiên | Resume độc lập với DB, một file cho triệu file nhỏ, phát hiện ghi dở bằng checksum |
| ADR-007 | mDNS + UDP multicast, hợp nhất theo `device_id` | mDNS phổ biến trên desktop; multicast là dự phòng khi mDNS bị chặn |
| ADR-008 | Pairing dùng PIN/QR + SAS, trust store SQLite | Không có PKI trung tâm; người dùng xác nhận kênh ngoài, fingerprint được ghim sau đó |

ADR chi tiết sẽ nằm trong `docs/adr/` khi cần.
