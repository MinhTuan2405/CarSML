#!/usr/bin/env bash
# Mở build/windows/CarSML.exe bằng Wine trong container, chạy smoke test, test menu và cho tài xế máy lái hết tuyến
# (headless, không cần GPU).
source "$(dirname "$0")/lib.sh"
[[ -f $WINDOWS_OUT/CarSML.exe ]] || die "Chưa có CarSML.exe, chạy scripts/build-windows.sh trước"
"$ROOT/scripts/setup-windows-target.sh"

step "Smoke test và test lái trên bản Windows bằng Wine"
rm -f "$LOG_DIR"/{smoke,drive,gpu-logic,gpu-relaunch,plain-game,menu-write,menu-read,menu-buttons,menu-broken,menu-safe,menu-fps}-windows.{log,rc} "$LOG_DIR/user-log-windows.log"
# Chạy từ thư mục khác, trong đường dẫn có dấu và khoảng trắng (mục 53).
docker run --rm --network none -v "$WINDOWS_OUT:/src:ro" -v "$LOG_DIR:/logs" "$TOOLCHAIN_IMAGE" bash -c '
  dir="/games/Trò chơi/CarSML"
  mkdir -p "$dir" && cp -r /src/* "$dir/" && cd /
  wine --version && wineboot -i >/dev/null 2>&1
  run() { # tên, giây, tham số...
    local name=$1 limit=$2 rc=0; shift 2
    timeout "$limit" wine "$dir/CarSML.exe" --headless "$@" >"/logs/$name.log" 2>&1 || rc=$?
    echo "$rc" >"/logs/$name.rc"
  }
  run smoke-windows 90 --smoke-test &
  run drive-windows 170 --fixed-fps 60 -- --drive-test route &
  run gpu-logic-windows 120 -- --gpu-test logic &
  run gpu-relaunch-windows 280 -- --gpu-test relaunch &
  # Mỗi nhánh một Wine prefix riêng vì các bài cùng ghi vào thư mục cài đặt của người chơi.
  (
    export WINEPREFIX=/tmp/prefix-a; cp -r /opt/wineprefix "$WINEPREFIX"
    run menu-write-windows 170 -- --menu-test write
    run menu-read-windows 170 -- --menu-test read
    run menu-buttons-windows 170 --fixed-fps 60 -- --menu-test buttons
  ) &
  (
    export WINEPREFIX=/tmp/prefix-b; cp -r /opt/wineprefix "$WINEPREFIX"
    run menu-broken-windows 170 -- --menu-test broken
    run menu-safe-windows 170 -- --safe-mode --menu-test safe
    run menu-fps-windows 170 -- --menu-test fps
  ) &
  wait
  # Chạy riêng để file log của người chơi là của đúng lần này.
  run plain-game-windows 120 --print-fps --quit-after 400
  find "$WINEPREFIX/drive_c/users" -path "*CarSML/logs/godot.log" -exec cp {} /logs/user-log-windows.log \;
'
for name in smoke-windows drive-windows gpu-{logic,relaunch}-windows menu-{write,read,buttons,broken,safe,fps}-windows; do
  check_result "$(cat "$LOG_DIR/$name.rc")" "$LOG_DIR/$name.log"
done
check_frame_limit "$LOG_DIR/plain-game-windows.log"
grep '^\[GPU\] Card: ' "$LOG_DIR/user-log-windows.log" || die "File log của người chơi không có thông tin card"
grep -F "[START] CarSML $(app_version)," "$LOG_DIR/user-log-windows.log" || die "File log của người chơi không có version"
# Người chơi gửi log này đi: phần game tự ghi không được kể tên tài khoản hay thư mục riêng.
if grep -iE '^\[(START|GPU|TRIP|UPDATE)\].*(users[\\/]|appdata)' "$LOG_DIR/user-log-windows.log"; then die "File log của người chơi có đường dẫn riêng"; fi
