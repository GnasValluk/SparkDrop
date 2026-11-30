# Changelog

Định dạng theo [Keep a Changelog](https://keepachangelog.com/), phiên bản theo [SemVer](https://semver.org/).

## [Unreleased]

### Added

- Khung Cargo workspace: `meshgate-proto`, `-net`, `-engine`, `-store`, `-api`, `-cli`.
- Frame codec v1 với kiểm tra giới hạn trước khi cấp phát + unit test.
- Control message v1 (postcard): HELLO/OFFER/ACCEPT/FILE_DONE/SESSION_DONE/ERROR/PING.
- Mutual TLS 1.3 với chứng chỉ tự ký, fingerprint pinning và identity bền vững.
- CLI `send` / `receive` một file, hash BLAKE3 theo chunk + digest toàn file.
- Engine: chunk sizing, hash, path policy chống traversal và tên Windows không hợp lệ.
- Integration test loopback: truyền file nhiều chunk, file rỗng, sai fingerprint, từ chối ghi đè.
- `meshgate nettest` đo băng thông TCP thô client/server.
- App Flutter: design tokens, theme sáng/tối, shell responsive, logo động, các màn hình khung.
- Bộ nhận diện: logo lục giác + mesh, wordmark, app icon; script sinh SVG.
- Tài liệu: UI/UX plan, brand, protocol draft, architecture, benchmarks.
- CI: Rust (fmt/clippy/test trên 3 HĐH), Flutter (analyze/test/build Windows).
- Script thiết lập môi trường Windows/macOS.

### Notes

- Chưa có tính năng truyền file end-to-end; xem lộ trình M1–M10 trong `plan.md`.
