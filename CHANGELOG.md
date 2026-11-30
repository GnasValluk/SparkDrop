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
- Integration test loopback: truyền file nhiều chunk trên 4 luồng, file rỗng, sai
  fingerprint, vượt hạn mức, từ chối ghi đè.
- `meshgate nettest` đo băng thông TCP thô client/server.
- App Flutter: design tokens, theme sáng/tối, shell responsive, logo động, các màn hình khung.
- Bộ nhận diện: logo lục giác + mesh, wordmark, app icon; script sinh SVG.
- Tài liệu: UI/UX plan, brand, protocol draft, architecture, benchmarks.
- CI: Rust (fmt/clippy/test trên 3 HĐH), Flutter (analyze/test/build Windows).
- Script thiết lập môi trường Windows/macOS.

### Notes

- UI Flutter vẫn dùng dữ liệu demo; tính năng truyền file mới có ở CLI (M1–M2).
