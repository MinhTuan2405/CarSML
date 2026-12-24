#!/usr/bin/env bash
# Chụp mọi màn hình menu ở 1920x1080, 1280x720, 2560x1440 và cabin ở ba mức đồ họa. Cần GPU và xvfb.
# WM=<đường dẫn openbox> thì kiểm cả chế độ toàn màn hình, vì X11 cần trình quản lý cửa sổ mới làm được việc đó.
# Dùng: scripts/shoot-menus.sh [thư mục ảnh, mặc định .scratch/menus]
source "$(dirname "$0")/lib.sh"
out=$(realpath -m "${1:-$ROOT/.scratch/menus}")
mkdir -p "$out"
build_linux_lib
godot_import
log=$LOG_DIR/menu-shots.log
rc=0
# user:// riêng để không đụng cài đặt của người đang dùng máy.
export XDG_DATA_HOME HAS_WM=${WM:+1}
XDG_DATA_HOME=$(mktemp -d "$out/.user-XXXX")
timeout 170 xvfb-run -a -s '-screen 0 2560x1440x24' bash -c '
  if [[ -n $1 ]]; then "$1" & sleep 1; fi
  "$2" --path "$3" -- --menu-shot "$4"
' _ "${WM:-}" "$GODOT" "$ROOT/game" "$out" >"$log" 2>&1 || rc=$?
rm -rf "$out"/.user-*
grep -E 'SHOT|ERROR' "$log" || true
[[ $rc -eq 0 ]] && ! grep -q 'SCRIPT ERROR' "$log" || die "Chụp menu hỏng (mã thoát $rc), xem $log"
echo "Ảnh: $out"
