# Đóng góp

Dự án phát hành theo giấy phép Apache 2.0. Quy trình tối thiểu:

## Nhánh

- `main` luôn xanh: build + test + analyze.
- Tính năng: `feat/<mốc>-<mô-tả>`, sửa lỗi: `fix/<mô-tả>`.
- Commit theo Conventional Commits: `feat(engine): add chunk scheduler`, `fix(ui): ...`.

## Trước khi mở PR

```bash
# Rust
cd core
cargo fmt --all
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace

# Flutter
cd app
dart format lib test
flutter analyze
flutter test
```

Hoặc chạy `./scripts/check.ps1` (Windows) / `make check`.

## Quy ước

- Không hard-code màu/kích thước trong `features/`; dùng token ở `lib/core/theme/`.
- Chuỗi người dùng nằm trong `lib/l10n/*.arb`; không nối chuỗi trong code.
- Rust: không `unwrap()` trong đường chạy thật; lỗi có ngữ cảnh.
- Thay đổi giao thức phải cập nhật `docs/protocol.md` + version/capability.
- Mỗi thay đổi hiệu năng phải kèm số đo trong `docs/benchmarks.md`.

## Định dạng commit

```
<type>(<scope>): <mô tả ngắn>

<body nếu cần>

Refs: #<issue>
```

`type`: `feat`, `fix`, `perf`, `refactor`, `docs`, `test`, `build`, `ci`, `chore`.
