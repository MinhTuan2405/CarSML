#!/usr/bin/env bash
# MỘT lệnh build và test toàn bộ, chạy được từ bản clone mới.
source "$(dirname "$0")/lib.sh"
S=$ROOT/scripts
"$S/check-environment.sh"
"$S/test-clean-worktrees.sh"
"$S/setup-windows-target.sh"

# DLL Windows và phần Linux không đụng nhau nên build cùng lúc.
"$S/build-windows.sh" --dll-only >"$LOG_DIR/build-dll.log" 2>&1 &
dll=$!
trap 'kill "$dll" 2>/dev/null || true' EXIT
"$S/test.sh"
wait "$dll" || { cat "$LOG_DIR/build-dll.log"; die "Build DLL hỏng"; }
trap - EXIT

# Clone mới chưa có game/models/ vẫn phải build và test được.
"$S/build-windows.sh" --allow-missing-models
"$S/test-windows.sh"
"$S/test-update.sh"
step "XONG: build và test toàn bộ đều đạt"
