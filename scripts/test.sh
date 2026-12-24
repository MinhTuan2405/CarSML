#!/usr/bin/env bash
# Kiểm tra trên Linux: format, clippy, test lõi, build .so, smoke test trong Godot headless.
source "$(dirname "$0")/lib.sh"
cd "$ROOT"

step "cargo fmt --check"
cargo fmt --all -- --check
step "cargo clippy"
cargo clippy --locked --workspace --all-targets -- -D warnings
step "cargo test"
cargo test --locked --workspace
step "Build .so"
build_linux_lib

step "Smoke test Godot headless (Linux)"
godot_import
log=$LOG_DIR/smoke-linux.log
rc=0
timeout 60 "$GODOT" --headless --path game -- --smoke-test >"$log" 2>&1 || rc=$?
check_smoke "$rc" "$log"
