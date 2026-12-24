#!/usr/bin/env bash
# Dựng mọi model trong game/models/ từ file gốc. Dùng: tools/build_models.sh [player|traffic|people]   (không ghi gì = dựng hết)
# Biến môi trường: MODEL_SRC  thư mục chứa volvo.glb, carpack.glb, service.glb (tải bằng tools/fetch_models.py)
#                  PEOPLE_SRC thư mục nguồn MakeHuman, thiếu thì tự tải (tools/people/fetch_sources.py), khoảng 1,9 GB sau khi giải nén
#                  BLENDER    đường dẫn Blender 5.2
set -euo pipefail; cd "$(dirname "$0")/.."
SRC=${MODEL_SRC:-$HOME/opt/objaverse/glb}; B=${BLENDER:-$HOME/opt/blender-5.2.6-linux-x64/blender}; OUT=$PWD/game/models; WHAT=${1:-all}
LOG=$(mktemp -d); trap 'rm -rf "$LOG"' EXIT; mkdir -p "$OUT"
case $WHAT in all|player|traffic|people) ;; *) echo "Không hiểu '$WHAT': dùng player, traffic hoặc people" >&2; exit 2 ;; esac

run() { # tên script nguồn tham số...
  local name=$1 script=$2 src=$SRC/$3; shift 3
  [ -f "$src" ] || { echo "Thiếu file gốc: $src" >&2; return 1; }
  if PYTHONUNBUFFERED=1 "$B" -b --python-exit-code 1 --python "$script" -- "$src" "$@" >"$LOG/$name" 2>&1
  then grep '^@@' "$LOG/$name" | sed "s/^@@/[$name] /"
  else echo "LỖI khi dựng $name:" >&2; tail -30 "$LOG/$name" >&2; return 1; fi
}

# Người đi bộ, người đi xe máy, xe máy; bảng mô tả ghi vào data/people/models.json.
people() {
  local mh=${PEOPLE_SRC:-$HOME/opt/objaverse/makehuman} name kind bad=0
  python3 -I tools/people/fetch_sources.py "$mh" >"$LOG/fetch" 2>&1 || { cat "$LOG/fetch" >&2; return 1; }
  # MPFB cài vào thư mục riêng, không đụng cấu hình Blender của người dùng.
  export BLENDER_USER_RESOURCES=$mh/blender
  if [ ! -d "$mh/blender/extensions/user_default/mpfb" ]; then
    mkdir -p "$mh/blender"
    "$B" --command extension install-file -r user_default --enable "$mh/mpfb-2.0.18.zip" >"$LOG/mpfb" 2>&1 || { tail -30 "$LOG/mpfb" >&2; return 1; }
  fi
  mkdir -p "$LOG/people"
  one() { # tên
    local args=(tools/people/person.py -- "$1" "$mh")
    case $1 in xe_*) args=(tools/people/bikes.py -- "$1") ;; esac
    PYTHONUNBUFFERED=1 "$B" -b --python-exit-code 1 --python "${args[@]}" "$OUT/$1.glb" "$LOG/people/$1.json" >"$LOG/$1" 2>&1 \
      || { echo "LỖI khi dựng $1:" >&2; grep -v 'Fra:\|INFO' "$LOG/$1" | tail -30 >&2; return 1; }
    grep '^@@' "$LOG/$1" | sed 's/^@@/[people]/'
  }
  local running=()
  for name in $(python3 tools/people/table.py --names); do
    # Xóa cả .import: còn nó mà mất ảnh đã tách thì Godot không tách lại, log báo sai UID.
    rm -f "$OUT/$name".glb "$OUT/$name".glb.import "$OUT/${name}"_*
    if [ ${#running[@]} -ge 5 ]; then wait "${running[0]}" || bad=1; running=("${running[@]:1}"); fi
    one "$name" & running+=($!)
  done
  for name in "${running[@]}"; do wait "$name" || bad=1; done
  [ $bad = 0 ] && python3 tools/people/table.py "$LOG/people" data/people/models.json
}

pids=()
if [ "$WHAT" = people ]; then people || exit 1; ls -l "$OUT"/nguoi_*.glb "$OUT"/lai_*.glb "$OUT"/xe_*.glb; exit 0; fi
if [ "$WHAT" != traffic ]; then rm -f "$OUT"/player_sedan* "$OUT"/volvo*; run player tools/prep_player_sedan.py volvo.glb "$OUT/player_sedan.glb" "$OUT/player_sedan_lod.glb" & pids+=($!); fi
if [ "$WHAT" != player ]; then
  run carpack tools/prep_traffic.py carpack.glb "$OUT" Sedan,Hatchback,SUV,Pickup,minivan & pids+=($!)
  run service tools/prep_traffic.py service.glb "$OUT" citybus,postvan & pids+=($!)
fi
if [ "$WHAT" = all ]; then people & pids+=($!); fi
bad=0; for p in "${pids[@]}"; do wait "$p" || bad=1; done
[ $bad = 0 ] && ls -l "$OUT"/*.glb
exit $bad
