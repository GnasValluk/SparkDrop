# Meshgate — Kiến trúc

## 1. Nguyên tắc

1. **Rust sở hữu dữ liệu, Flutter sở hữu pixels.** Không có byte nội dung file nào đi qua Dart.
2. **Một nguồn sự thật cho giao thức.** `meshgate-proto` là bản thực thi của `docs/protocol.md`.
3. **Không chặn UI.** Mọi I/O nằm trong Rust; Dart chỉ nhận sự kiện đã giới hạn tần suất.
4. **Trạng thái bền vững trước, UI sau.** Resume ghi xuống đĩa trước khi báo "đã tạm dừng".
5. **Cấu hình qua dữ liệu, không qua `cfg` rải rác.** Khác biệt nền tảng nằm ở adapter.

## 2. Lớp

```
┌────────────────────────────────────────────────────────────┐
│ Flutter UI — Windows / macOS / Android / iOS               │
│  features/, core/theme, core/widgets, l10n                 │
├────────────────────────────────────────────────────────────┤
│ flutter_rust_bridge v2                                     │
│  commands (Dart → Rust) · streams (Rust → Dart)            │
├────────────────────────────────────────────────────────────┤
│ meshgate-api        public types + facade                  │
│ meshgate-engine     chunker · scheduler · resume · hash    │
│ meshgate-net        discovery · TLS · connections          │
│ meshgate-proto      frame · manifest · codec               │
│ meshgate-store      SQLite · trust · history · settings    │
└────────────────────────────────────────────────────────────┘
```

| Crate | Trách nhiệm | Không được làm |
|---|---|---|
| `meshgate-proto` | Encode/decode frame, manifest, version | I/O, async, platform |
| `meshgate-net` | mDNS/UDP discovery, PIN/QR pairing, TLS, accept/connect, heartbeat | Đọc/ghi file nội dung |
| `meshgate-engine` | Chunk, queue, ACK, hash, resume, path policy | Mở UI, biết widget |
| `meshgate-store` | Schema, migration, query | Giữ socket |
| `meshgate-api` | Facade cho FFI, DTO, event | Logic mạng/đĩa |
| `meshgate-cli` | Nettest, send/receive harness | Phụ thuộc Flutter |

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

### Discovery và ghép đôi

```
discovery::DiscoverySession
  ├─ UDP multicast 239.255.42.42:47201 ─┐
  ├─ mDNS _meshgate._tcp.local. ─────────┤→ bảng hợp nhất theo device_id (TTL 90 s)
  └─ nhập tay host:port ─────────────────┘
        → CLI/UI chọn peer
          → pair_listen / pair_connect (mutual TLS riêng)
            → PAIR_REQUEST (PIN hoặc token QR)
              → trust store: Unknown / Trusted / Changed
                → SAS 6 số, xác nhận hai phía
                  → upsert trusted_devices
```

- `meshgate-net` không phụ thuộc SQLite: pairing nhận callback `TrustLookup`, CLI/API
  ánh xạ `TrustVerdict` sang `PairTrust`.
- Discovery chỉ gợi ý địa chỉ và fingerprint; quyết định tin cậy nằm ở SAS + trust store.
- Announce phát trên mọi interface IPv4; bản ghi trùng `device_id` chỉ hiện một lần.

## 4. FFI

- `flutter_rust_bridge` v2, sinh code trong `app/lib/bridge/` (không sửa tay).
- Lệnh trả về nhanh; việc dài trả `session_id` và tiến trình qua stream.
- Kiểu qua biên: `String`, `Vec<u8>` chỉ cho metadata nhỏ; nội dung file dùng path/fd.
- Mobile: truyền file descriptor (Android `ParcelFileDescriptor`, iOS security-scoped URL đã mở).
- Lỗi: một enum `ApiError { code, message, retryable }`; không panic qua FFI.
- Mọi hàm public có `#[frb]` rõ ràng, không expose type nội bộ.

## 5. Đa nền tảng

| Nền tảng | Rust target | Ghi chú |
|---|---|---|
| Windows | `x86_64-pc-windows-msvc` | MSIX/exe, ký số |
| macOS | `aarch64-apple-darwin`, `x86_64-apple-darwin` | universal, notarize |
| Android | `aarch64-linux-android`, `armv7-linux-androideabi`, `x86_64-linux-android` | `cargo-ndk` |
| iOS | `aarch64-apple-ios`, `aarch64-apple-ios-sim` | xcframework |

Adapter nền tảng: key store, app-data path, tray/notification, multicast lock, foreground service. Phần lõi không biết những thứ này.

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
- Dữ liệu dở nằm cạnh file đích (`.meshgate-part`); trạng thái resume là journal
  append-only theo phiên trong `<thư-mục-nhận>/.meshgate-state/<session>.journal`,
  không trong DB. Journal có checksum từng bản ghi để bỏ qua đuôi ghi dở.
- Log: `tracing` JSON, xoay vòng, không chứa nội dung file; xuất zip khi người dùng yêu cầu.

## 8. Bảo mật

- TLS 1.3 mutual, fingerprint pinning; trust store là nguồn quyết định.
- Ghép đôi: PIN 6 số hoặc token QR 32 byte dùng một lần; SAS 6 số bắt buộc với
  thiết bị lạ; fingerprint đổi so với trust store bị chặn.
- Discovery (UDP/mDNS) là dữ liệu chưa xác thực: không cấp quyền, chỉ dùng địa chỉ
  và pin tạm thời.
- Path policy tập trung ở `meshgate-engine::paths` (M1), có unit test traversal/tên Windows.
- Giới hạn tài nguyên ở mọi biên: frame, manifest, kết nối, đề nghị.
- Không tự mở file nhận; không chạy shell; không theo symlink.
- Fuzz parser trước mỗi release; CI chạy `cargo-fuzz` theo lịch.

## 9. Kiểm thử

| Tầng | Ở đâu | Chạy khi |
|---|---|---|
| Unit | trong từng crate | mỗi PR |
| Property | `meshgate-engine`, `meshgate-proto` | mỗi PR |
| Integration loopback | `core/crates/meshgate-net/tests/` (M1–M5) | mỗi PR |
| Fuzz | `tools/fuzz/` | nightly |
| Benchmark | `meshgate-cli nettest` + B1–B6 | thủ công/theo mốc |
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
