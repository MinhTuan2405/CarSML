#!/usr/bin/env bash
# Dựng mọi model trong game/models/ từ file gốc. Dùng: tools/build_models.sh [player|traffic]   (không ghi gì = dựng hết)
# Biến môi trường: MODEL_SRC  thư mục chứa volvo.glb, carpack.glb, service.glb (tải bằng tools/fetch_models.py)
#                  BLENDER    đường dẫn Blender 5.2
set -euo pipefail; cd "$(dirname "$0")/.."
SRC=${MODEL_SRC:-$HOME/opt/objaverse/glb}; B=${BLENDER:-$HOME/opt/blender-5.2.6-linux-x64/blender}; OUT=$PWD/game/models; WHAT=${1:-all}
LOG=$(mktemp -d); trap 'rm -rf "$LOG"' EXIT; mkdir -p "$OUT"
case $WHAT in all|player|traffic) ;; *) echo "Không hiểu '$WHAT': dùng player hoặc traffic" >&2; exit 2 ;; esac

run() { # tên script nguồn tham số...
  local name=$1 script=$2 src=$SRC/$3; shift 3
  [ -f "$src" ] || { echo "Thiếu file gốc: $src" >&2; return 1; }
  if PYTHONUNBUFFERED=1 "$B" -b --python-exit-code 1 --python "$script" -- "$src" "$@" >"$LOG/$name" 2>&1
  then grep '^@@' "$LOG/$name" | sed "s/^@@/[$name] /"
  else echo "LỖI khi dựng $name:" >&2; tail -30 "$LOG/$name" >&2; return 1; fi
}

pids=()
if [ "$WHAT" != traffic ]; then rm -f "$OUT"/player_sedan* "$OUT"/volvo*; run player tools/prep_player_sedan.py volvo.glb "$OUT/player_sedan.glb" "$OUT/player_sedan_lod.glb" & pids+=($!); fi
if [ "$WHAT" != player ]; then
  run carpack tools/prep_traffic.py carpack.glb "$OUT" Sedan,Hatchback,SUV,Pickup,minivan & pids+=($!)
  run service tools/prep_traffic.py service.glb "$OUT" citybus,postvan & pids+=($!)
fi
bad=0; for p in "${pids[@]}"; do wait "$p" || bad=1; done
[ $bad = 0 ] && ls -l "$OUT"/*.glb
exit $bad
