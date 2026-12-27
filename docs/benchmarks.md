# Benchmarks

> Mọi số liệu được đo bằng `sparkdrop nettest` ngay trước mỗi lần benchmark.
> Điền theo từng mốc; không xóa số cũ, thêm dòng mới để thấy xu hướng.

## Môi trường đo

| Trường | Giá trị |
|---|---|
| Ngày | 2026-12-03 |
| SparkDrop | 0.1.0 |
| Máy A | HP Victus 16-e0xxx, Ryzen 5 5600H (6C/12T), 8 GB RAM |
| Máy B | cùng máy — đo loopback, không phải LAN |
| Kết nối | loopback (`127.0.0.1`) |
| HĐH | Windows 11 Home 10.0.26300 |
| Ghi chú | Số M9 là loopback: đo pipeline, không dùng để tính KPI LAN |

## Băng thông TCP thô (`nettest`)

| Luồng | Thời gian | Tổng byte | Tốc độ | Ghi chú |
|---|---|---|---|---|
| 1 | 10 s | 19.075 MiB | 1.907,5 MiB/s | loopback, release, `--port 47310` |

## Kiểm thử chức năng M1–M9 (loopback, không phải benchmark LAN)

| Ngày | Build | Dữ liệu | Kết quả | Hash |
|---|---|---|---|---|
| 2026-11-30 | debug (`cargo build`) | 1 GiB một file, loopback, 1 luồng (M1) | 253 MB/s, 4,24 s | SHA-256 khớp |
| 2026-11-30 | debug (`cargo build`) | 1 GiB một file, loopback, `--streams 4` (M2) | 515 MB/s, 2,09 s | SHA-256 khớp |
| 2026-11-30 | debug (`cargo build`) | 4 GiB một file, loopback, luồng thích ứng (M2) | 420 MB/s, 10,2 s, 4 luồng | SHA-256 khớp |
| 2026-12-01 | release | 20.000 × 4 KB, loopback, `--streams 4` (M3) | 1.944 file/s, 10,29 s | Digest phiên khớp |
| 2026-12-01 | release | 20.000 × 4 KB, loopback, `--streams 8` (M3) | 2.400 file/s, 8,33 s | Digest phiên khớp |
| 2026-12-01 | release | 6 MiB một file, loopback, cắt 1 lần (M4) | 1 reconnect, 0 byte gửi lại | Digest + nội dung khớp |
| 2026-12-01 | release | 6 MiB một file, loopback, cắt 3 lần ở ~20/50/80% (M4) | 3 reconnect, 6.291.789 byte wire / 6.291.789 byte logic, 8,7 s (gồm 7 s backoff) | Digest + nội dung khớp |
| 2026-12-01 | release | 256 MiB một file, loopback, kill tiến trình gửi rồi `--resume` (M4) | chỉ gửi lại 92,3 MB (176,1 MB đã nhận), 0,87 s | SHA-256 khớp, journal + part được dọn |
| 2026-12-02 | debug | 2 tiến trình, `pair 127.0.0.1:47310 --pin` (M5) | SAS `752 610` khớp hai phía, cả hai trust DB có bản ghi | Fingerprint khớp |
| 2026-12-02 | debug | 2 tiến trình, `pair --qr` (M5) | QR 32-byte token + fp pin, SAS `278 015` khớp | Fingerprint khớp |
| 2026-12-02 | debug | 2 tiến trình, PIN sai (M5) | Cả hai phía `AUTH_FAILED`, không ghi trust DB | Đúng |
| 2026-12-02 | debug | 2 tiến trình, QR bị sửa `fp` (M5) | TLS `certificate fingerprint mismatch`, không ghi trust DB | Đúng |
| 2026-12-02 | debug | `pair --listen` + `discover --seconds 6` (M5) | Thấy 1 peer qua mDNS/UDP, đúng tên/port/fp | Đúng |
| 2026-12-02 | debug | Ghép lại thiết bị đã tin cậy (M5) | `trust: known device`, bỏ qua nhắc SAS | Đúng |
| 2026-12-03 | release | 1 GiB một file, loopback, luồng thích ứng (M9) | 254,6 MB/s, 4,22 s, RAM đỉnh 12,0 MiB | Digest phiên khớp |
| 2026-12-03 | release | 1 GiB một file, loopback, `--streams 4` (M9) | 244,3 MB/s, 4,39 s, RAM đỉnh 12,3 MiB | Digest phiên khớp |
| 2026-12-03 | release | 1 GiB một file, loopback, `--streams 8` (M9) | 249,0 MB/s, 4,31 s, RAM đỉnh 12,3 MiB | Digest phiên khớp |
| 2026-12-03 | release | Soak 20 s × 240 vòng × 16 MiB, loopback (M9) | 3,75 GiB, 201,0 MB/s, RSS đỉnh 15,3 MiB, tăng 5,4 MiB | Digest + kích thước khớp từng vòng |
| 2026-12-03 | release | B3: 100.000 × 4 KB, một thư mục, loopback, `--streams 8` | 940 file/s, 106,4 s, 409,6 MB | Digest phiên + SHA-256 file đầu/cuối khớp |
| 2026-12-03 | release | B3: 20.000 × 4 KB, một thư mục, loopback, `--streams 8` | 1.146 file/s, 17,5 s | Digest phiên khớp |
| 2026-12-03 | release | B3: 20.000 × 4 KB chia 8 thư mục, loopback, `--streams 8` | 1.556 file/s, 12,9 s | Digest phiên khớp |

> Số trên chỉ xác nhận pipeline TLS + đa luồng + chunk/batch + ghi đĩa hoạt
> động; chưa dùng để tính KPI. Benchmark LAN thật sẽ chạy bằng bản release
> giữa hai máy.
>
> **B3 trên máy đo này bị chặn bởi chi phí tạo file, không phải pipeline.**
> Vòng lặp Rust chỉ `create + write 4 KB + set mtime` (cùng máy, cùng ổ NVMe,
> Windows Defender bật) đạt:
>
> | Số file | Luồng | Thời gian | Tốc độ |
> |---|---|---|---|
> | 20.000, một thư mục | 8 | 14,8 s | 1.348 file/s |
> | 20.000, một thư mục | 1 | 19,0 s | 1.054 file/s |
> | 20.000, 8 thư mục | 8 | 7,8 s | 2.567 file/s |
> | 100.000, một thư mục | 8 | 82,6 s | 1.210 file/s |
>
> Tạo file rỗng cũng chỉ 1.675 file/s (20.000 file, 8 luồng, một thư mục), nên
> giới hạn nằm ở metadata/open của NTFS + quét trực tuyến, không phải ở dữ liệu
> 4 KB. Pipeline đạt 78 % tốc độ vòng lặp thô khi ghi 100.000 file vào một thư
> mục; KPI 3.000 file/s **không thể đạt** trên cấu hình này dù tối ưu thêm.
> Con số 2.550/3.030 file/s ghi ở bản trước không tái lập được trên máy này và
> đã được thay bằng bảng đo ở trên.
>
> Thay đổi kéo theo (2026-12-03):
>
> - Ghi batch qua pool 8 luồng cố định thay vì mỗi kết nối tự gom 8 luồng
>   (trước đây 8 batch × 8 luồng = 64 luồng cùng một thư mục).
> - Tạo thư mục cha một lần cho mỗi batch thay vì mỗi file.
> - Journal ghi cả batch trong một lần lấy khóa (`Journal::record_many`).
> - Node chỉ giữ 256 mục file gần nhất trong `TransferView`; trước đây mỗi file
>   phải quét tuyến tính danh sách và Flutter nhận lại toàn bộ danh sách sau
>   mỗi lần poll.


## KPI

| Chỉ số | Mục tiêu | Đo được | Đạt |
|---|---|---|---|
| 1 file lớn desktop ↔ desktop | ≥ 90% TCP thô | — (loopback 254,6 MB/s; chưa có LAN) | — |
| 1 file lớn có mobile | ≥ 80% TCP thô | — (chưa có thiết bị thật) | — |
| RAM đỉnh desktop | < 150 MB | 15,3 MiB cho tiến trình test core; chưa gồm UI Flutter | ⚠️ một phần |
| RAM đỉnh mobile | < 100 MB | — | — |
| 100k × 4 KB (SSD) | ≥ 3.000 file/s | 940 file/s (100k × 4 KB, một thư mục); trần tạo file thô 1.210 file/s | ❌ (giới hạn NTFS/AV) |
| Resume | 0 byte thừa > 1 chunk/luồng | 0 byte thừa sau 3 lần cắt (loopback 6 MiB) | ✅ loopback |
| Sai lệch dữ liệu | 0 | 0 (loopback M1–M9, gồm soak 240 vòng) | ✅ loopback |
| Chọn file → byte đầu | < 2 s | — | — |

## Soak và profiling (M9)

Harness: `core/crates/sparkdrop-net/tests/soak.rs`

```bash
# Ngắn (CI, 4 vòng 4 MiB) — chạy trong `cargo test` bình thường
cargo test -p sparkdrop-net --test soak

# Dài, có đo RSS
SPARKDROP_SOAK_SECONDS=60 SPARKDROP_SOAK_FILE_MIB=16 SPARKDROP_SOAK_STREAMS=4 \
  cargo test -p sparkdrop-net --release --test soak -- --ignored --nocapture
```

| Tham số | Mặc định | Ý nghĩa |
|---|---|---|
| `SPARKDROP_SOAK_SECONDS` | 60 | Ngân sách thời gian (0 = chỉ chạy `ITERATIONS`) |
| `SPARKDROP_SOAK_ITERATIONS` | 0 | Số vòng tối thiểu |
| `SPARKDROP_SOAK_FILE_MIB` | 16 | Kích thước payload |
| `SPARKDROP_SOAK_STREAMS` | thích ứng | Số luồng cố định |
| `SPARKDROP_SOAK_MAX_GROWTH_MIB` | 64 | Ngưỡng RSS tăng cho phép |

Kết quả 2026-12-03 (release, loopback, 4 luồng):

- 240 vòng trong 20,03 s, tổng 4.026.531.840 byte (3,75 GiB), 201,0 MB/s.
- RSS đỉnh 15,3 MiB; tăng 5,4 MiB so với lúc bắt đầu — nằm trong ngưỡng 64 MiB.
- Mỗi vòng so digest phiên và kích thước file nhận; không vòng nào lệch.
- 1 GiB một file: 4,22 s (254,6 MB/s) khi để thích ứng, chậm hơn khoảng 4 %
  khi ép 4 hoặc 8 luồng. Trên loopback, đĩa là giới hạn, không phải mạng.

Chưa chạy: soak 24 giờ liên tục (mới 20 s), `netem` mất gói/trễ, và mọi phép đo
LAN thật. Vì vậy các ô KPI LAN ở trên vẫn để trống thay vì suy ra từ loopback.

> Lưu ý khi đọc %: `nettest` loopback đạt 1.907,5 MiB/s vì chỉ đẩy byte qua
> socket, không chạm đĩa. Chia tốc độ truyền file (có hash + ghi + fsync) cho
> con số đó sẽ cho 13 %, không phản ánh KPI LAN. KPI chỉ tính khi đo giữa hai
> máy thật, với `nettest` chạy ngay trước trên cùng kết nối.

## Kịch bản

| Mã | Dữ liệu | Trạng thái | Throughput | % TCP thô | CPU | RAM đỉnh |
|---|---|---|---|---|---|---|
| B1 | 1 file 10 GB | chưa chạy | — | — | — | — |
| B2 | 1 file 100 GB | chưa chạy | — | — | — | — |
| B3 | 100.000 × 4 KB | loopback, 8 luồng, một thư mục | 940 file/s (106,4 s, 409,6 MB) | — | — | — |
| B4 | 10.000 × 1 MB | chưa chạy | — | — | — | — |
| B5 | 20 GB / 50.000 file | chưa chạy | — | — | — | — |
| B6 | Ngắt 3 lần + resume | loopback, 6 MiB, 3 lần cắt | 0,72 MB/s (gồm backoff), wire 1:1 | — | — | — |
| B6b | Kill tiến trình + resume | loopback, 256 MiB, `--resume` | 92,3 MB gửi lại / 268,4 MB, 0,87 s | — | — | — |

## Ma trận thiết bị

| Cặp | B1 | B2 | B3 | B4 | B5 | B6 |
|---|---|---|---|---|---|---|
| Windows ↔ Windows (Ethernet) | — | — | — | — | — | — |
| Windows ↔ macOS (WiFi 5 GHz) | — | — | — | — | — | — |
| Android ↔ Windows | — | — | — | — | — | — |
| iOS ↔ macOS | — | — | — | — | — | — |
| Android ↔ iOS | — | — | — | — | — | — |

## Nhật ký

| Ngày | Mốc | Thay đổi | Kết quả |
|---|---|---|---|
| 2026-12-27 | Unreleased | `ACK_BATCH=1`/10 ms, `CONNECT_BURST=32`, cache handle chunk, đọc/ghép chunk và batch một lần vào bộ đệm khung, journal flush một lần mỗi `record_many` | Soak release loopback 64 MiB × 4 luồng, 6 s: trước thay đổi (baseline `fe20b8d`) 1,14–1,21 GB ở 184–200 MB/s, RSS đỉnh 13,0–15,3 MiB; sau thay đổi 1,34–1,41 GB ở 223–232 MB/s, RSS đỉnh 13,1–13,8 MiB; digest từng vòng khớp. Chưa đo trên LAN/Android thật |
| 2026-12-04 | 0.2.0 | Soak harness sau thay đổi route set/failover/`SpeedMeter` | Loopback release, 16 MiB × 4 luồng, 20,1 s: 268 vòng, 4,50 GB, 223,7 MB/s; RSS 13,2 → 17,3 MiB (+6,5 MiB); digest khớp |
| 2026-12-17 | v6 | `START_STREAMS=4`, gộp ACK lô 2 mỗi 50 ms, nhận nhiều phiên song song qua một listener, gửi nhiều tệp nhiều đường | Soak release loopback, 16 MiB × 4 luồng, 12,01 s: 218 vòng, 3.657.433.088 byte, 304,5 MB/s; RSS đỉnh 14,3 MiB (+5,2 MiB); digest từng vòng khớp. Chưa đo LAN/Android 7 + hotspot 2,4 GHz trên phần cứng thật |
| 2026-12-03 | M9 | B3 + pool ghi batch cố định 8 luồng; node giữ 256 file gần nhất | 100k × 4 KB một thư mục: 940 file/s (trần tạo file thô 1.210 file/s); 20k chia 8 thư mục: 1.556 file/s; digest + SHA-256 khớp |
| 2026-12-03 | M9 | Fuzz/proptest parser, soak harness, timeout handshake, rà soát bảo mật | proptest 10 property × 512 case pass; phát hiện và sửa panic UTF-8 trong `parse_fingerprint`; soak 20 s tăng RSS 5,4 MiB, digest khớp |
| 2026-12-01 | M4 | Journal resume + pause/cancel + reconnect | Loopback 6 MiB cắt 3 lần: 3 reconnect, 0 byte gửi lại, digest + nội dung khớp; 256 MiB kill + `--resume`: gửi lại 92,3 MB, SHA-256 khớp |
| 2026-12-01 | M3 | Manifest theo trang + batch + thư mục | Loopback 20k × 4 KB: digest khớp, 2.400 file/s (release, 8 luồng) |
| 2026-11-30 | M2 | N kết nối dữ liệu + adaptive streams | Loopback 1 GiB 4 luồng: hash khớp, 515 MB/s (debug) |
| 2026-11-30 | M1 | TLS mutual + CLI send/receive | Loopback 1 GiB: hash khớp, 253 MB/s (debug) |
| — | M0 | Khung dự án | Chưa đo |

## KPI đa kết nối 0.2.0 — chờ kiểm chứng trên phần cứng

Các số dưới đây **chưa được đo** trên phần cứng thật. Chúng chỉ là tiêu chí
nghiệm thu; không dùng làm số liệu công bố. Ghi kết quả thật (ngày, máy, link,
digest) vào bảng khi có thiết bị.

| Kịch bản | Kỳ vọng | Trạng thái |
|---|---|---|
| Wi-Fi LAN 2,4 GHz, 1 GiB, 60 s | Không hiện "—"; không khoảng lặng; ETA đúng; digest khớp | chờ kiểm chứng |
| Nghỉ dữ liệu 3 s (bóp băng thông) | `waiting` rồi `slow`, không báo mất kết nối | chờ kiểm chứng |
| Ethernet cáp trực tiếp | Tự thấy hoặc manual IP; gửi thành công | chờ kiểm chứng |
| USB tethering Windows ↔ Android | QR dùng IP RNDIS; gửi 100 MB; digest khớp | chờ kiểm chứng |
| Hotspot Android | QR dùng IP AP; gửi thành công | chờ kiểm chứng |
| Wi-Fi Direct Android ↔ Android | Tạo/tham gia nhóm < 15 s; gửi 100 MB; đóng nhóm sạch | chờ kiểm chứng |
| Peer có Wi-Fi + USB | Đề xuất đúng đường nhanh hơn; chọn tay được | chờ kiểm chứng |
| Rút USB giữa truyền | Failover sang Wi-Fi ≤ 5 s; resume đúng | chờ kiểm chứng |
| Manual IP khác subnet (tắt mDNS) | Ghép PIN/SAS + gửi được | chờ kiểm chứng |
| QR cũ không có `kind` | Vẫn parse và ghép bình thường | unit test Rust |
| Fingerprint sai trên mọi route | Bị từ chối, không ghi trust | unit test Rust |

### Kết quả đã kiểm chứng trong CI/loopback

| Hạng mục | Kết quả |
|---|---|
| `cargo test --workspace -- --test-threads=1` | pass toàn bộ (gồm scoring, route book, SpeedMeter, pairing QR cũ/mới, store migration) |
| `flutter analyze` / `flutter test` | pass; widget test cho waiting/slow/route chip, nhãn đề xuất, Connection Center empty state và parse model |
| `cargo check --workspace --all-targets` | pass |
| Protocol | v6 (`CAP_CHAT`, frame `0x0F`), chat lưu SQLite schema v5, nhiều phiên nhận song song |
| `cargo test --workspace -- --test-threads=1` (v6) | pass: store chat CRUD/dedupe/unread/cleanup, node chat validation/trust/dedupe + multi-path send + discovery grace, `inbound.rs` chat roundtrip/reject và receiver cancel, `loopback.rs` 19 test |
| Flutter v6 (2026-12-17) | `dart format`, `flutter analyze`, `flutter test` (65 test), `flutter build windows --debug`, `flutter build apk --debug` đều pass |
