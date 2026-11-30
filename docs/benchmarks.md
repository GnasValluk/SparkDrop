# Benchmarks

> Mọi số liệu được đo bằng `meshgate nettest` ngay trước mỗi lần benchmark.
> Điền theo từng mốc; không xóa số cũ, thêm dòng mới để thấy xu hướng.

## Môi trường đo

| Trường | Giá trị |
|---|---|
| Ngày | — |
| Meshgate | 0.1.0 |
| Máy A | — |
| Máy B | — |
| Kết nối | — |
| HĐH | — |
| Ghi chú | — |

## Băng thông TCP thô (`nettest`)

| Luồng | Thời gian | Tổng byte | Tốc độ | Ghi chú |
|---|---|---|---|---|
| 1 | 10 s | — | — | — |

## Kiểm thử chức năng M1–M2 (loopback, không phải benchmark LAN)

| Ngày | Build | Dữ liệu | Kết quả | Hash |
|---|---|---|---|---|
| 2026-11-30 | debug (`cargo build`) | 1 GiB một file, loopback, 1 luồng (M1) | 253 MB/s, 4,24 s | SHA-256 khớp |
| 2026-11-30 | debug (`cargo build`) | 1 GiB một file, loopback, `--streams 4` (M2) | 515 MB/s, 2,09 s | SHA-256 khớp |
| 2026-11-30 | debug (`cargo build`) | 4 GiB một file, loopback, luồng thích ứng (M2) | 420 MB/s, 10,2 s, 4 luồng | SHA-256 khớp |

> Số trên chỉ xác nhận pipeline TLS + đa luồng + chunk + ghi đĩa hoạt động; chưa
> dùng để tính KPI. Benchmark LAN thật sẽ chạy bằng bản release giữa hai máy.

## KPI

| Chỉ số | Mục tiêu | Đo được | Đạt |
|---|---|---|---|
| 1 file lớn desktop ↔ desktop | ≥ 90% TCP thô | — | — |
| 1 file lớn có mobile | ≥ 80% TCP thô | — | — |
| RAM đỉnh desktop | < 150 MB | — | — |
| RAM đỉnh mobile | < 100 MB | — | — |
| 100k × 4 KB (SSD) | ≥ 3.000 file/s | — | — |
| Resume | 0 byte thừa > 1 chunk/luồng | — | — |
| Sai lệch dữ liệu | 0 | — | — |
| Chọn file → byte đầu | < 2 s | — | — |

## Kịch bản

| Mã | Dữ liệu | Trạng thái | Throughput | % TCP thô | CPU | RAM đỉnh |
|---|---|---|---|---|---|---|
| B1 | 1 file 10 GB | chưa chạy | — | — | — | — |
| B2 | 1 file 100 GB | chưa chạy | — | — | — | — |
| B3 | 100.000 × 4 KB | chưa chạy | — | — | — | — |
| B4 | 10.000 × 1 MB | chưa chạy | — | — | — | — |
| B5 | 20 GB / 50.000 file | chưa chạy | — | — | — | — |
| B6 | Ngắt 3 lần + resume | chưa chạy | — | — | — | — |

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
| 2026-11-30 | M2 | N kết nối dữ liệu + adaptive streams | Loopback 1 GiB 4 luồng: hash khớp, 515 MB/s (debug) |
| 2026-11-30 | M1 | TLS mutual + CLI send/receive | Loopback 1 GiB: hash khớp, 253 MB/s (debug) |
| — | M0 | Khung dự án | Chưa đo |
