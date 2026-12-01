# Changelog

Định dạng theo [Keep a Changelog](https://keepachangelog.com/), phiên bản theo [SemVer](https://semver.org/).

## [Unreleased]

### Added

- Khung Cargo workspace: `meshgate-proto`, `-net`, `-engine`, `-store`, `-api`, `-cli`.
- Frame codec v1 với kiểm tra giới hạn trước khi cấp phát + unit test.
- Control message v2 (postcard): HELLO/OFFER/ACCEPT/FILE_DONE/SESSION_DONE/ERROR/PING.
- Mutual TLS 1.3 với chứng chỉ tự ký, fingerprint pinning và identity bền vững.
- CLI `send` / `receive` một file, hash BLAKE3 theo chunk + digest toàn file.
- N kết nối dữ liệu với `session_token` + `DATA_HELLO`/`DATA_READY`; mọi kết nối
  phải dùng cùng chứng chỉ với kết nối control.
- `CHUNK_ACK` gộp (2 chunk hoặc 250 ms), giới hạn in-flight `2 × chunk_size`
  mỗi kết nối và hàng đợi chunk dùng chung.
- Số luồng thích ứng: bắt đầu 2, thử thêm tới 8 (desktop) / 4 (mobile), bỏ luồng
  nếu throughput không tăng ≥ 10%. CLI có `--streams <n>` để cố định.
- Engine: chunk sizing, hash, path policy chống traversal và tên Windows không hợp lệ.
- Engine: `ChunkLayout`, `InFlight`, `AdaptiveStreams` thuần, có unit test.
- M3: `OFFER` chỉ còn tóm tắt; manifest theo trang tối đa 1.000 mục, `file_id`
  tuần tự, hỗ trợ file, thư mục rỗng và giới hạn 5.000.000 mục/phiên.
- M3: batch file nhỏ hơn 256 KiB (tối đa 4 MiB hoặc 4.096 file/batch) với
  codec phòng thủ `encode_batch`/`decode_batch`.
- M3: ghi batch song song trong một tác vụ blocking, ghi trực tiếp vào đích và
  gộp `FILES_DONE` để tránh một frame control/fsync cho mỗi file nhỏ.
- M3: truyền cả cây thư mục, tạo thư mục đích, khôi phục `mtime` file/thư mục,
  kiểm tra dung lượng trống và `max_items` trước khi nhận.
- M3: chính sách trùng tên `rename` (mặc định), `overwrite`, `skip`,
  `skip-identical`; CLI có `--overwrite`, `--skip`, `--skip-identical`.
- M3: session digest BLAKE3 trên toàn bộ digest file theo thứ tự manifest.
- Integration test loopback: truyền file nhiều chunk trên 4 luồng, file rỗng,
  cây thư mục có mtime, 300 file nhỏ nhiều trang manifest, ba chính sách trùng
  tên, sai fingerprint, vượt hạn mức.
- `meshgate nettest` đo băng thông TCP thô client/server.
- App Flutter: design tokens, theme sáng/tối, shell responsive, logo động, các màn hình khung.
- Bộ nhận diện: logo lục giác + mesh, wordmark, app icon; script sinh SVG.
- Tài liệu: UI/UX plan, brand, protocol draft, architecture, benchmarks.
- CI: Rust (fmt/clippy/test trên 3 HĐH), Flutter (analyze/test/build Windows).
- Script thiết lập môi trường Windows/macOS.

### Notes

- UI Flutter vẫn dùng dữ liệu demo; tính năng truyền file mới có ở CLI (M1–M3).
