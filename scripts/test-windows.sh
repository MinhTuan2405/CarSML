#!/usr/bin/env bash
# Mở build/windows/CarSML.exe bằng Wine trong container, chạy smoke test, test menu và cho tài xế máy lái hết tuyến
# (headless, không cần GPU).
source "$(dirname "$0")/lib.sh"
[[ -f $WINDOWS_OUT/CarSML.exe ]] || die "Chưa có CarSML.exe, chạy scripts/build-windows.sh trước"
"$ROOT/scripts/setup-windows-target.sh"

step "Smoke test và test lái trên bản Windows bằng Wine"
rm -f "$LOG_DIR"/{smoke,drive,menu-write,menu-read,menu-buttons,menu-broken}-windows.{log,rc}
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
  ) &
  wait
'
for name in smoke-windows drive-windows menu-{write,read,buttons,broken}-windows; do
  check_result "$(cat "$LOG_DIR/$name.rc")" "$LOG_DIR/$name.log"
done
