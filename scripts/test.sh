#!/usr/bin/env bash
# Kiểm tra trên Linux: format, clippy, test lõi, build .so, smoke test và test lái trong Godot headless.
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

step "Smoke test, tài xế máy, đồng hồ và tiếng xe trong cảnh, Godot headless (Linux)"
godot_import
# Các bài không đụng nhau và không cần GPU nên chạy cùng lúc.
declare -A pids
timeout 60 "$GODOT" --headless --path game -- --smoke-test >"$LOG_DIR/smoke-linux.log" 2>&1 &
pids[smoke-linux]=$!
for mode in route crash keys controls camera; do
  timeout 400 "$GODOT" --headless --fixed-fps 60 --path game -- --drive-test "$mode" >"$LOG_DIR/drive-$mode.log" 2>&1 &
  pids[drive-$mode]=$!
done
timeout 170 "$GODOT" --headless --audio-driver Dummy --fixed-fps 60 --path game res://dev/gauge_test.tscn >"$LOG_DIR/gauges.log" 2>&1 &
pids[gauges]=$!
bad=0
for name in smoke-linux drive-route drive-crash drive-keys drive-controls drive-camera gauges; do
  rc=0
  wait "${pids[$name]}" || rc=$?
  (check_result "$rc" "$LOG_DIR/$name.log") || bad=1
done
[[ $bad -eq 0 ]] || die "Có bài test Godot không đạt"

step "Test menu, cài đặt và cập nhật (headless)"
# user:// của mỗi bài nằm ở thư mục tạm riêng, không đụng cài đặt của người đang dùng máy.
users=$(mktemp -d)
trap 'rm -rf "$users"' EXIT
menu_test() { # <bài> <thư mục user> [tham số Godot...]
  local mode=$1 user=$2 rc=0; shift 2
  mkdir -p "$users/$user"
  XDG_DATA_HOME=$users/$user timeout 170 "$GODOT" --headless "$@" --path game -- --menu-test "$mode" >"$LOG_DIR/menu-$mode.log" 2>&1 || rc=$?
  echo "$rc" >"$users/$mode.rc"
}
# read phải chạy sau write, ở tiến trình khác nhưng cùng thư mục: đó là "tắt mở lại game vẫn giữ cài đặt".
{ menu_test write a; menu_test read a; } &
for mode in broken quit layout offer update; do menu_test "$mode" "$mode" & done
menu_test buttons buttons --fixed-fps 60 &
wait
for mode in write read broken quit layout offer update buttons; do
  (check_result "$(cat "$users/$mode.rc")" "$LOG_DIR/menu-$mode.log" | grep -v 'MENU. PASS') || bad=1
done
[[ $bad -eq 0 ]] || die "Có bài test menu không đạt"

step "Test tiếng xe (headless, driver âm thanh Dummy)"
log=$LOG_DIR/car-audio.log
rc=0
timeout 60 "$GODOT" --headless --audio-driver Dummy --path game --script res://audio/car_audio_test.gd >"$log" 2>&1 || rc=$?
cat "$log"
if [[ $rc -ne 0 ]] || ! grep -qx '\[AUDIO\] RESULT PASS' "$log" || grep -q 'ERROR' "$log"; then
  die "Test tiếng xe FAIL (mã thoát $rc), xem $log"
fi
