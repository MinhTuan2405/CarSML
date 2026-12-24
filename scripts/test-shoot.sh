#!/usr/bin/env bash
# Thử phần báo lỗi của tools/shoot.sh, scripts/shoot-menus.sh, tools/record_car_audio.sh: cho chúng gọi một Godot giả cố tình làm thiếu
# ảnh, treo, báo SCRIPT ERROR... và xem mã thoát cùng câu báo. Không cần GPU, không đụng ảnh hay bản thu thật.
set -euo pipefail
src=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(realpath "$(mktemp -d)")
trap 'rm -rf -- "${tmp:?}"' EXIT

# Bản sao vừa đủ của repo: script chạy trong đó nên log và kết quả đều nằm ở thư mục tạm.
repo=$tmp/repo
mkdir -p "$repo"/{game/bin,game/models,data/roads,tools} "$repo/scripts/docker" "$tmp/bin"
cp "$src"/scripts/{lib.sh,shoot-menus.sh} "$repo/scripts/"
cp "$src"/scripts/docker/Dockerfile "$repo/scripts/docker/"
cp "$src"/tools/{shoot,record_car_audio}.sh "$repo/tools/"

# `cargo` giả chỉ để build_linux_lib đi qua; `uv` giả đóng vai bước phân tích; `xvfb-run` giả chạy thẳng lệnh.
printf '#!/bin/sh\nmkdir -p "%s/target/debug"; : >"%s/target/debug/libcarsml_godot.so"\n' "$repo" "$repo" >"$tmp/bin/cargo"
printf '#!/bin/sh\nfor d; do :; done\n[ "$FAKE" = no_chart ] || echo x >"$d/spectrogram.png"\n[ "$FAKE" != measure_fails ]\n' >"$tmp/bin/uv"
printf '#!/bin/bash\nwhile [[ $1 == -* ]]; do [[ $1 == -s ]] && shift; shift; done\nexec "$@"\n' >"$tmp/bin/xvfb-run"
# Godot giả: đọc danh sách ảnh ở FAKE_FILES, làm hỏng theo FAKE.
cat >"$tmp/bin/godot" <<'G'
#!/bin/bash
[[ " $* " == *" --import "* ]] && exit 0
dir=
for a; do
  [[ $prev == --shot || $prev == --menu-shot ]] && dir=$a
  [[ $a == --out=* ]] && dir=${a#--out=}
  prev=$a
done
first=1
for f in $FAKE_FILES; do
  if [[ $first == 1 ]]; then
    first=0
    case $FAKE in
      missing) continue ;;
      hangs) sleep 30 ;;
      cut_file) printf '\x89PNG' >"$dir/$f"; continue ;;
    esac
  fi
  # Khối IEND là 8 byte cuối của mọi PNG trọn vẹn.
  printf '\x89PNG....\x49\x45\x4e\x44\xae\x42\x60\x82' >"$dir/$f"
done
[[ $FAKE != extra ]] || printf '\x89PNG....\x49\x45\x4e\x44\xae\x42\x60\x82' >"$dir/la.png"
[[ $FAKE != script_error ]] || echo "SCRIPT ERROR: Invalid call."
[[ $FAKE != leak ]] || echo "ERROR: 3 resources still in use at exit."
[[ $FAKE == no_result ]] || echo "[SHOT] RESULT PASS"
[[ $FAKE != crash ]] || exit 134
G
chmod +x "$tmp"/bin/*
# lib.sh đưa $CARGO_HOME/bin lên đầu PATH, nên trỏ nó vào thư mục giả.
export CARGO_HOME=$tmp GODOT=$tmp/bin/godot SHOOT_SECONDS=60 RECORD_SECONDS=60
unset WM

bad=0
ok() { echo "[SHOOT-TEST] PASS $1"; }
fail() { echo "[SHOOT-TEST] FAIL $1"; sed 's/^/    /' "$tmp/out"; bad=1; }
# expect <tên> <mã 0 hay 1> <chữ phải có trong báo cáo> <FAKE> <lệnh...>
expect() {
  local name=$1 want=$2 text=$3 rc=0; export FAKE=$4; shift 4
  "$@" >"$tmp/out" 2>&1 || rc=$?
  if [[ $((rc != 0)) == "$want" ]] && grep -qF -- "$text" "$tmp/out"; then ok "$name"; else fail "$name (mã $rc, cần chữ '$text')"; fi
}

shoot=$repo/tools/shoot.sh menus=$repo/scripts/shoot-menus.sh record=$repo/tools/record_car_audio.sh shots=$tmp/shots
export FAKE_FILES="dung_yen.png dung_yen_sau.png tang_toc.png phanh_gap.png phanh_gap_ghe_lai.png cua_phai.png cua_phai_ghe_lai.png"
expect shoot_complete 0 "Đủ 7 ảnh" none "$shoot" body "$shots"
# Ảnh của lần chạy trước còn nằm đó cũng không được tính là ảnh lần này.
expect shoot_missing_despite_old_file 1 "thiếu 1/7 ảnh: dung_yen" missing "$shoot" body "$shots"
[[ ! -e $shots/dung_yen.png && -e $shots/tang_toc.png ]] && ok shoot_drops_stale_file || fail shoot_drops_stale_file
SHOOT_SECONDS=1 expect shoot_cut_off 1 "bị cắt vì quá 1 giây" hangs "$shoot" body "$shots"
expect shoot_truncated_file 1 "thiếu 1/7 ảnh: dung_yen" cut_file "$shoot" body "$shots"
expect shoot_script_error 1 "SCRIPT ERROR" script_error "$shoot" body "$shots"
expect shoot_leak 1 "still in use" leak "$shoot" body "$shots"
expect shoot_crash 1 "mã 134" crash "$shoot" body "$shots"
expect shoot_unlisted_image 1 "ngoài danh sách: la" extra "$shoot" body "$shots"
expect shoot_unknown_mode 1 "Không hiểu chế độ 'bodi'" none "$shoot" bodi
# Mọi chế độ đều có danh sách: Godot giả không ra ảnh nào thì chế độ nào cũng phải kêu thiếu.
FAKE_FILES=
for mode in '' close drive gauges lights seat shifter camera chase body manual roads signs gps route; do
  expect "shoot_${mode:-views}_has_a_list" 1 "ảnh: " none "$shoot" $mode "$shots/"
done
expect menus_missing 1 "menu_chinh_f3_1280" none "$menus" "$shots"
expect menus_no_result 1 "mã 1" no_result "$menus" "$shots"
SHOOT_SECONDS=1 FAKE_FILES=x.png expect menus_cut_off 1 "bị cắt vì quá 1 giây" hangs "$menus" "$shots"
[[ -z $(find "$shots" -name '.moi-*') ]] && ok no_leftover_folder || fail no_leftover_folder

FAKE_FILES="master.wav engine.wav tires.wav wind.wav state.csv"
expect record_complete 0 "Bản thu và ảnh phổ" none "$record"
expect record_missing_wav 1 "thiếu: master.wav" missing "$record"
expect record_script_error 1 "Thu hỏng" script_error "$record"
expect record_measure_fails 1 "Phân tích bản thu không đạt" measure_fails "$record"
expect record_no_chart 1 "thiếu spectrogram.png" no_chart "$record"
RECORD_SECONDS=1 expect record_cut_off 1 "bị cắt vì quá 1 giây" hangs "$record"
FAKE_FILES="master.wav engine.wav gearbox.wav"
expect record_gearbox_missing_events 1 "thiếu: events.csv" none "$record" gearbox

[[ $bad -eq 0 ]] || { echo "[SHOOT-TEST] RESULT FAIL"; exit 1; }
echo "[SHOOT-TEST] RESULT PASS"
