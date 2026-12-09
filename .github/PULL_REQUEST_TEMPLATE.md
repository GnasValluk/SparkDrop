# Pull request

## Summary

<!-- What changes, and why? Link the issue with "Refs: #123". -->

## Platforms affected

- [ ] Rust core (`core/`)
- [ ] Windows
- [ ] Android
- [ ] macOS
- [ ] iOS / iOS Simulator
- [ ] Docs, scripts, CI

## Checks

- [ ] `cargo fmt --all -- --check`
- [ ] `cargo clippy --workspace --all-targets -- -D warnings`
- [ ] `cargo test --workspace -- --test-threads=1`
- [ ] `dart format lib test` and `flutter analyze` in `app/`
- [ ] `flutter test` in `app/`
- [ ] Built the affected platform (Windows, APK, macOS or iOS Simulator)
- [ ] Updated `CHANGELOG.md` for user-visible changes
- [ ] Updated `docs/` when protocol, behaviour or packaging changed

## Notes

<!-- Screenshots, measurements, open questions, or anything reviewers should know. -->
