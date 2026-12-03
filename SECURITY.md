# Chính sách bảo mật

## Báo lỗi

Repo này là riêng tư. Gửi báo cáo qua GitHub Security Advisory của repo hoặc liên hệ trực tiếp chủ repo. **Không** mở issue công khai cho lỗ hổng chưa được vá.

Bao gồm: phiên bản, nền tảng, bước tái hiện, tác động, log đã lọc (không kèm nội dung file).

## Phạm vi

- Parser frame/manifest (`sparkdrop-proto`).
- TLS, fingerprint pinning, ghép đôi (`sparkdrop-net`).
- Path traversal, ghi đè ngoài thư mục đích (`sparkdrop-engine`).
- Rò rỉ khóa riêng, log chứa dữ liệu nhạy cảm.
- FFI: panic qua biên, use-after-free, rò rỉ handle.

## Nguyên tắc thiết kế

- Không có chế độ truyền rõ.
- Không tự mở file nhận, không chạy shell, không theo symlink.
- Giới hạn cứng cho frame, manifest, kết nối, đề nghị.
- Mặc định yêu cầu xác nhận; tự động nhận chỉ với thiết bị tin cậy và có thể tắt.

## Công bố

Sau khi vá: ghi mục trong `CHANGELOG.md`, mô tả tác động và phiên bản đã sửa, không công bố chi tiết khai thác trước khi người dùng có bản vá.
