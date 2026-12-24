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
step "Chỉ system/frame_limit.gd được gán Engine.max_fps"
if grep -rnE 'Engine\.max_fps *= ' game --include='*.gd' --exclude-dir=dev --exclude='*_test.gd' | grep -v '^game/system/frame_limit.gd:'; then
  die "Dùng FrameLimit.ask thay cho gán Engine.max_fps"
fi
step "Tấm ảnh biển báo: chữ không cụt ở mép ô, ảnh đúng bản vẽ"
uv run -q tools/signs/draw_atlas.py --check
step "Build .so"
build_linux_lib

step "Smoke test, tài xế máy, đồng hồ, tiếng xe trong cảnh, chọn card và giới hạn FPS, Godot headless (Linux)"
godot_import
# user:// của mỗi bài nằm ở thư mục tạm, không đụng cài đặt của người đang dùng máy.
users=$(mktemp -d)
trap 'rm -rf "$users"' EXIT
# Các bài không đụng nhau và không cần GPU nên chạy cùng lúc, nhiều nhất chừng này bài: mỗi bài dựng cả cảnh, tốn tới gần 1 GB RAM, và hơn 50
# bài một lúc từng làm máy dùng chung hết RAM.
at_once=${TESTS_AT_ONCE:-24}
wait_for_room() { while (($(jobs -rp | wc -l) >= at_once)); do sleep 0.2; done; }
declare -A pids
timeout 60 "$GODOT" --headless --path game -- --smoke-test >"$LOG_DIR/smoke-linux.log" 2>&1 &
pids[smoke-linux]=$!
for mode in route manual crash keys controls camera brake manual_keys lights gamepad gamepad_parts chase chase_blocks poles poles_ct hill shifter trip stream_fast stream_lanes stream_rebuild stream_trip stream_levels stream_quit town town_drive net_merge net_straight net_left net_seams net_view net_trip net_traffic hnhp_drive hnhp_scene hnhp_seams hnhp_trip guide_right guide_wrong_turn guide_missed_exit guide_no_way hnhp_guide signs hnhp_signs hnhp_traffic hnhp_queue hnhp_hit hnhp_posts hnhp_lamps; do
  wait_for_room
  timeout 400 "$GODOT" --headless --fixed-fps 60 --path game -- --drive-test "$mode" >"$LOG_DIR/drive-$mode.log" 2>&1 &
  pids[drive-$mode]=$!
done
# Model người và xe máy khớp bảng data/people/models.json; clone mới chưa dựng model thì bài tự bỏ qua phần file.
wait_for_room
timeout 170 "$GODOT" --headless --path game -- --people test >"$LOG_DIR/people.log" 2>&1 &
pids[people]=$!
timeout 170 "$GODOT" --headless --audio-driver Dummy --fixed-fps 60 --path game res://dev/gauge_test.tscn >"$LOG_DIR/gauges.log" 2>&1 &
pids[gauges]=$!
for mode in logic relaunch cap; do
  XDG_DATA_HOME=$users/gpu-$mode timeout 280 "$GODOT" --headless --audio-driver Dummy --path game -- --gpu-test "$mode" >"$LOG_DIR/gpu-$mode.log" 2>&1 &
  pids[gpu-$mode]=$!
done
XDG_DATA_HOME=$users/plain timeout 170 "$GODOT" --headless --audio-driver Dummy --path game --print-fps --quit-after 500 >"$LOG_DIR/plain-game.log" 2>&1 &
pids[plain-game]=$!
bad=0
for name in smoke-linux drive-route drive-manual drive-crash drive-keys drive-controls drive-camera drive-brake drive-manual_keys drive-lights drive-gamepad drive-gamepad_parts drive-chase drive-chase_blocks drive-poles drive-poles_ct drive-hill drive-shifter drive-trip drive-stream_fast drive-stream_lanes drive-stream_rebuild drive-stream_trip drive-stream_levels drive-stream_quit drive-town drive-town_drive drive-net_merge drive-net_straight drive-net_left drive-net_seams drive-net_view drive-net_trip drive-net_traffic drive-hnhp_drive drive-hnhp_scene drive-hnhp_seams drive-hnhp_trip drive-guide_right drive-guide_wrong_turn drive-guide_missed_exit drive-guide_no_way drive-hnhp_guide drive-signs drive-hnhp_signs drive-hnhp_traffic drive-hnhp_queue drive-hnhp_hit drive-hnhp_posts drive-hnhp_lamps people gauges gpu-logic gpu-relaunch gpu-cap; do
  rc=0
  wait "${pids[$name]}" || rc=$?
  (check_result "$rc" "$LOG_DIR/$name.log") || bad=1
done
wait "${pids[plain-game]}" || { tail -20 "$LOG_DIR/plain-game.log"; bad=1; }
(check_frame_limit "$LOG_DIR/plain-game.log") || bad=1
[[ $bad -eq 0 ]] || die "Có bài test Godot không đạt"

step "Test menu, cài đặt và cập nhật (headless)"
menu_test() { # <bài> <thư mục user> [tham số Godot...]
  local mode=$1 user=$2 rc=0 flags=; shift 2
  [[ $mode != safe ]] || flags=--safe-mode
  mkdir -p "$users/$user"
  XDG_DATA_HOME=$users/$user timeout 170 "$GODOT" --headless "$@" --path game -- $flags --menu-test "$mode" >"$LOG_DIR/menu-$mode.log" 2>&1 || rc=$?
  echo "$rc" >"$users/$mode.rc"
}
# read phải chạy sau write, ở tiến trình khác nhưng cùng thư mục: đó là "tắt mở lại game vẫn giữ cài đặt".
{ menu_test write a; menu_test read a; } &
{ menu_test trip trip --fixed-fps 60; menu_test trip_back trip --fixed-fps 60; } &
for mode in broken safe fps quit layout offer update; do menu_test "$mode" "$mode" & done
menu_test buttons buttons --fixed-fps 60 &
menu_test controls controls --fixed-fps 60 &
menu_test trip_roads trip_roads --fixed-fps 60 &
menu_test routes routes --fixed-fps 60 &
wait
for mode in write read broken safe fps quit layout offer update buttons controls routes trip trip_back trip_roads; do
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
