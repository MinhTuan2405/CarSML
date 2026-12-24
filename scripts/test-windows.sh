#!/usr/bin/env bash
# Mở build/windows/CarSML.exe bằng Wine trong container và chạy smoke test (headless, không cần GPU).
source "$(dirname "$0")/lib.sh"
[[ -f $WINDOWS_OUT/CarSML.exe ]] || die "Chưa có CarSML.exe, chạy scripts/build-windows.sh trước"
"$ROOT/scripts/setup-windows-target.sh"

step "Smoke test Windows bằng Wine"
log=$LOG_DIR/smoke-windows.log
rc=0
# Chạy từ thư mục khác, trong đường dẫn có dấu và khoảng trắng (mục 53).
docker run --rm --network none -v "$WINDOWS_OUT:/src:ro" "$TOOLCHAIN_IMAGE" bash -c '
  dir="/games/Trò chơi/CarSML"
  mkdir -p "$dir" && cp -r /src/* "$dir/" && cd /
  wine --version
  timeout 90 wine "$dir/CarSML.exe" --headless --smoke-test
' >"$log" 2>&1 || rc=$?
check_smoke "$rc" "$log"
