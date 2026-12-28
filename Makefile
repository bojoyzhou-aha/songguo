SHELL := /bin/bash
.DEFAULT_GOAL := next
export FLUTTER_SUPPRESS_ANALYTICS := true
export DART_SUPPRESS_ANALYTICS := true
export CI := true

# A local build cache is optional. A fresh checkout uses the developer's SDKs.
export PATH := $(CURDIR)/.cache/flutter/bin:$(CURDIR)/.cache/bin:$(HOME)/.cargo/bin:$(PATH)
ifneq ($(wildcard .cache/flutter/bin/flutter),)
export PUB_CACHE := $(CURDIR)/.cache/pub
endif
ifneq ($(wildcard .cache/rustup/toolchains/1.100.0-*),)
export RUSTUP_HOME := $(CURDIR)/.cache/rustup
export RUSTUP_TOOLCHAIN := 1.100.0
endif

.PHONY: next doctor deps core bridge check run score apk verify-apk emulator smoke android-setup

next:
	@awk '/^- \[ \] SG-/ { print; found=1; exit } END { if (!found) print "无待办项" }' docs/todolist.md

doctor:
	@rustc --version
	@cargo --version
	@bash tools/android.sh doctor

deps:
	flutter --no-version-check pub get --enforce-lockfile
	cargo fetch --locked

core:
	cargo fmt --all -- --check
	cargo clippy --locked --workspace --all-targets -- -D warnings
	cargo test --locked --workspace

# Generated bindings are checked in. Regenerate only after changing rust/src/api.rs.
bridge: deps
	flutter_rust_bridge_codegen generate

check: deps core
	dart format --output=none --set-exit-if-changed lib/main.dart lib/src/catalog.dart lib/src/library lib/src/playback hook test
	flutter analyze --no-pub lib test hook
	cargo build --locked -p songguo_bridge
	FRB_DART_LOAD_EXTERNAL_LIBRARY_NATIVE_LIB_DIR="$(CURDIR)/target/debug" flutter test --no-pub -r expanded
	python3 -B -m unittest discover -s tools -p 'test_*.py'

run: deps
	@test -n "$(DEVICE)" || { echo '请用 flutter devices 获取设备 ID，再运行 make run DEVICE=设备ID'; exit 2; }
	bash tools/android.sh run

score:
	@test -f "$(CSV)" || { echo '用法 make score CSV=private/runs.csv'; exit 2; }
	python3 -B tools/score.py "$(CSV)"

apk: deps
	bash tools/android.sh build

verify-apk:
	bash tools/android.sh verify

android-setup:
	bash tools/android.sh setup

emulator:
	bash tools/android.sh emulator

smoke:
	bash tools/android.sh smoke
