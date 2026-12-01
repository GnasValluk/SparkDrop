.PHONY: setup check test rust-test flutter-test run build-branding

setup:
	cd app && flutter pub get && flutter gen-l10n
	cd core && cargo fetch

check:
	cd core && cargo fmt --all -- --check
	cd core && cargo clippy --workspace --all-targets -- -D warnings
	cd core && cargo test --workspace
	cd app && dart format --output=none --set-exit-if-changed lib test
	cd app && flutter analyze
	cd app && flutter test

test: check

run:
	cd app && flutter run -d windows

build-branding:
	node tools/branding/generate.mjs
	node tools/branding/rasterize.mjs
