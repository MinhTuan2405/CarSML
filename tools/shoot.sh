#!/usr/bin/env bash
# Chụp ảnh trong game ở 1920x1080. Dùng: tools/shoot.sh [close|drive|gauges|lights|seat|shifter|town] [thư mục ảnh]
#   không ghi gì: các góc mẫu ở điểm đầu và ba gương, in thêm FPS; mặc định lưu .scratch/shots
#   close       : cận cảnh từng phần của xe; mặc định lưu .scratch/closeups
#   drive       : tài xế máy lái hết tuyến, chụp ở vài mốc; mặc định lưu .scratch/drive
#   gauges      : góc ghế lái lúc 0, 60, 100 km/h, lùi, đánh lái, kèm số của lõi; mặc định lưu .scratch/gauges
#   lights      : từng loại đèn lúc trời tối và ban ngày, đèn báo, gạt mưa; mặc định lưu .scratch/lights
#   seat        : ba tư thế ghế, ba gương trước và sau khi chỉnh, màn hình chỉnh; mặc định lưu .scratch/seat
#   shifter     : cần số ở từng số của số sàn và số tự động; mặc định lưu .scratch/shifter
#   town        : ngã tư đô thị mẫu, trong xe và ngoài phố, kèm số lệnh vẽ; mặc định lưu .scratch/town. TOWN_VIEWS=ten1,ten2 để chụp vài góc
set -euo pipefail; cd "$(dirname "$0")/.."; G=${GODOT:-$HOME/opt/godot/Godot_v4.8-stable_linux.x86_64}
MODE=; DEF=.scratch/shots; FIXED=()
case ${1:-} in
  close) MODE=close; DEF=.scratch/closeups; shift ;;
  gauges) MODE=gauges; DEF=.scratch/gauges; FIXED=(--fixed-fps 30); shift ;;
  seat) MODE=seat; DEF=.scratch/seat; FIXED=(--fixed-fps 60); shift ;;
  shifter) MODE=shifter; DEF=.scratch/shifter; FIXED=(--fixed-fps 60); shift ;;
  lights) MODE=lights; DEF=.scratch/lights; FIXED=(--fixed-fps 60); shift ;;
  town) MODE=town; DEF=.scratch/town; shift ;;
  drive) MODE=drive; DEF=.scratch/drive; FIXED=(--fixed-fps 15); shift ;;
esac
OUT=$(realpath -m "${1:-$DEF}"); mkdir -p "$OUT"
timeout 300 "$G" --headless --path game --import 2>&1 | grep -E 'SCRIPT ERROR|Parse' || true
timeout 180 xvfb-run -a -s '-screen 0 1920x1080x24' "$G" --path game --resolution 1920x1080 "${FIXED[@]}" -- --shot "$OUT" $MODE 2>&1 | grep -E '@@|SCRIPT|ERROR|WARNING|gd:' || true
