# Benchmarks

> Mọi số liệu được đo bằng `sparkdrop nettest` ngay trước mỗi lần benchmark.
> Điền theo từng mốc; không xóa số cũ, thêm dòng mới để thấy xu hướng.

## Môi trường đo

| Trường | Giá trị |
|---|---|
| Ngày | — |
| SparkDrop | 0.1.0 |
| Máy A | — |
| Máy B | — |
| Kết nối | — |
| HĐH | — |
| Ghi chú | — |

## Băng thông TCP thô (`nettest`)

| Luồng | Thời gian | Tổng byte | Tốc độ | Ghi chú |
|---|---|---|---|---|
| 1 | 10 s | — | — | — |

## Kiểm thử chức năng M1–M5 (loopback, không phải benchmark LAN)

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

> Số trên chỉ xác nhận pipeline TLS + đa luồng + chunk/batch + ghi đĩa hoạt
> động; chưa dùng để tính KPI. Benchmark LAN thật sẽ chạy bằng bản release
> giữa hai máy.
>
> Trên máy đo Windows này, riêng vòng lặp tạo + ghi + set mtime 20.000 file
> 4 KB đạt ~2.550 file/s tuần tự và ~3.030 file/s với 8 luồng. Pipeline M3 đạt
> ~2.400 file/s với 8 luồng, tức gần sát chi phí hệ thống tệp; KPI 3.000 file/s
> của B3 cần thêm tối ưu ghi song song/ít syscall hơn.

## KPI

| Chỉ số | Mục tiêu | Đo được | Đạt |
|---|---|---|---|
| 1 file lớn desktop ↔ desktop | ≥ 90% TCP thô | — | — |
| 1 file lớn có mobile | ≥ 80% TCP thô | — | — |
| RAM đỉnh desktop | < 150 MB | — | — |
| RAM đỉnh mobile | < 100 MB | — | — |
| 100k × 4 KB (SSD) | ≥ 3.000 file/s | — | — |
| Resume | 0 byte thừa > 1 chunk/luồng | 0 byte thừa sau 3 lần cắt (loopback 6 MiB) | ✅ loopback |
| Sai lệch dữ liệu | 0 | 0 (loopback M1–M4) | ✅ loopback |
| Chọn file → byte đầu | < 2 s | — | — |

## Kịch bản

| Mã | Dữ liệu | Trạng thái | Throughput | % TCP thô | CPU | RAM đỉnh |
|---|---|---|---|---|---|---|
| B1 | 1 file 10 GB | chưa chạy | — | — | — | — |
| B2 | 1 file 100 GB | chưa chạy | — | — | — | — |
| B3 | 100.000 × 4 KB | chưa chạy | — | — | — | — |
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
| 2026-12-01 | M4 | Journal resume + pause/cancel + reconnect | Loopback 6 MiB cắt 3 lần: 3 reconnect, 0 byte gửi lại, digest + nội dung khớp; 256 MiB kill + `--resume`: gửi lại 92,3 MB, SHA-256 khớp |
| 2026-12-01 | M3 | Manifest theo trang + batch + thư mục | Loopback 20k × 4 KB: digest khớp, 2.400 file/s (release, 8 luồng) |
| 2026-11-30 | M2 | N kết nối dữ liệu + adaptive streams | Loopback 1 GiB 4 luồng: hash khớp, 515 MB/s (debug) |
| 2026-11-30 | M1 | TLS mutual + CLI send/receive | Loopback 1 GiB: hash khớp, 253 MB/s (debug) |
| — | M0 | Khung dự án | Chưa đo |
