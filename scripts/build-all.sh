#!/usr/bin/env bash
# MỘT lệnh build và test toàn bộ, chạy được từ bản clone mới.
source "$(dirname "$0")/lib.sh"
S=$ROOT/scripts
started=$(mktemp)
start_times
timed "check-environment.sh" "$S/check-environment.sh"
timed "test-clean-worktrees.sh" "$S/test-clean-worktrees.sh"
timed "test-shoot.sh" "$S/test-shoot.sh"
timed "test-runner.sh" "$S/test-runner.sh"
timed "setup-windows-target.sh" "$S/setup-windows-target.sh"

# DLL Windows và phần Linux không đụng nhau nên build cùng lúc.
"$S/build-windows.sh" --dll-only >"$LOG_DIR/build-dll.log" 2>&1 &
dll=$!
trap 'kill "$dll" 2>/dev/null || true' EXIT
timed "test.sh, gồm các bước trên" "$S/test.sh"
wait "$dll" || { cat "$LOG_DIR/build-dll.log"; die "Build DLL hỏng"; }
trap - EXIT

# Clone mới chưa có game/models/ vẫn phải build và test được.
timed "build-windows.sh" "$S/build-windows.sh" --allow-missing-models
timed "test-windows.sh" "$S/test-windows.sh"
timed "test-update.sh" "$S/test-update.sh"
timed "test-installer.sh" "$S/test-installer.sh"
step "Rà mọi log của lần chạy này: không có ERROR, WARNING nào ngoài các ca âm"
bad=0
while read -r log; do
  if odd_warnings "$log" | sed "s#^#$(basename "$log"): #"; then bad=1; fi
done < <(find "$LOG_DIR" "$ROOT/.scratch/update-test/logs" -name '*.log' -newer "$started" | sort)
rm -f "$started"
[[ $bad -eq 0 ]] || die "Log có cảnh báo lạ, xem các dòng trên"
print_times
step "XONG: build và test toàn bộ đều đạt"
