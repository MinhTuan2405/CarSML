#!/usr/bin/env bash
# Chụp ảnh trong game ở 1920x1080 (góc mẫu thì in thêm FPS). Dùng: tools/shoot.sh [close] [thư mục ảnh]
#   không có "close": 4 góc mẫu, mặc định lưu .scratch/shots
#   close           : cận cảnh từng phần của xe, mặc định lưu .scratch/closeups
set -euo pipefail; cd "$(dirname "$0")/.."; G=${GODOT:-$HOME/opt/godot/Godot_v4.8-stable_linux.x86_64}
MODE=; DEF=.scratch/shots; if [ "${1:-}" = close ]; then MODE=close; DEF=.scratch/closeups; shift; fi
OUT=$(realpath -m "${1:-$DEF}"); mkdir -p "$OUT"
timeout 300 "$G" --headless --path game --import 2>&1 | grep -E 'SCRIPT ERROR|Parse' || true
timeout 180 xvfb-run -a -s '-screen 0 1920x1080x24' "$G" --path game --resolution 1920x1080 -- --shot "$OUT" $MODE 2>&1 | grep -E '@@|SCRIPT|gd:' || true
