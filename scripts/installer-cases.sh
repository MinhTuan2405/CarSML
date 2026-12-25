#!/usr/bin/env bash
# Chạy trong container Wine, do scripts/test-installer.sh gọi: các ca cài và gỡ. Mỗi ca một Wine prefix nên chạy song song được.
# scripts/update-cases.sh nạp file này để lấy các hàm cài, gỡ cho ca "cài rồi tự cập nhật rồi gỡ".
#
# Đầu vào: /setup.exe bản đang thử; /package nội dung ZIP của nó; /small/<version>.exe bộ cài gói tí hon (scripts/test-installer.sh dựng),
# đủ cho các ca không cần mở game.
KEY='HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\CarSML'
# Dấu cách, dấu tiếng Việt, ngoặc và & là những thứ hay làm hỏng đường dẫn.
FOLDER="Trò chơi (x86) & bạn"

fail() { echo "[SETUP] FAIL $*"; touch /tmp/failed; }
pass() { echo "[SETUP] PASS $*"; }
is() { if [[ $2 == "$3" ]]; then pass "$1"; else fail "$1: '$2', đáng lẽ '$3'"; fi; }
have() { if [[ -e $2 ]]; then pass "$1"; else fail "$1: không có $2"; fi; }
gone() { if [[ ! -e $2 && ! -L $2 ]]; then pass "$1"; else fail "$1: còn $(find "$2" | head -20 | paste -sd' ')"; fi; }

# Wine prefix riêng; đặt USER_DIR (user:// của game), DESK, MENU, GAME.
open_prefix() { # <ca>
  export WINEPREFIX=/tmp/setup-$1
  cp -r /opt/wineprefix "$WINEPREFIX"
  local home; home=$(echo "$WINEPREFIX"/drive_c/users/*/AppData | grep -v Public | head -1)
  USER_DIR=$home/Roaming/CarSML
  MENU="$home/Roaming/Microsoft/Windows/Start Menu/Programs/CarSML.lnk"
  DESK=$(dirname "$home")/Desktop/CarSML.lnk
  GAME="/games-$1/$FOLDER/CarSML"
}
windows_path() { # Wine thấy ổ C: của prefix cả ở Z:, còn người chơi thì chỉ thấy C:
  local path=$1
  if [[ $path == "$WINEPREFIX/drive_c/"* ]]; then path=C:/${path#"$WINEPREFIX/drive_c/"}; else path=Z:$path; fi
  echo "${path//\//\\}"
}
# Mã thoát ở RC. NSIS đòi /D không có dấu nháy, nên đường dẫn có dấu cách phải đi thành nhiều tham số.
run_setup() { # <file exe> <thư mục Linux, rỗng là để bộ cài tự chọn> [tham số...]
  local exe=$1 to=$2; shift 2
  local words=()
  [[ -z $to ]] || read -ra words <<<"/D=$(windows_path "$to")"
  RC=0
  (cd / && timeout 150 wine "$exe" /S "$@" "${words[@]}") >>/logs/setup-wine.log 2>&1 || RC=$?
}
# Chờ tới khi prefix đang dùng không còn tiến trình Windows nào. Mã 124 là quá hạn.
wait_prefix() { timeout 100 "$(command -v wineserver || echo /usr/lib/x86_64-linux-gnu/wine/wineserver)" --wait; }
# Bộ gỡ tự chép mình ra thư mục tạm rồi chạy tiếp ở đó, nên chờ tới khi prefix không còn tiến trình nào.
uninstall() { # <thư mục cài> [tham số...]
  local dir=$1; shift
  (cd / && timeout 100 wine "$dir/CarSML-go-cai-dat.exe" /S "$@") >>/logs/setup-wine.log 2>&1
  wait_prefix
}
# Như `uninstall` nhưng lấy được mã thoát, ở RC: gọi thẳng thì bộ gỡ thoát 0 ngay còn bản chép nó sinh ra mới làm việc. Ở đây tự chép rồi chạy với
# `_?=` như chính NSIS làm; như /D, `_?=` đứng cuối và không được có dấu nháy.
uninstall_checked() { # <thư mục cài>
  local copy=/tmp/go-${WINEPREFIX##*/}.exe words
  cp "$1/CarSML-go-cai-dat.exe" "$copy"
  read -ra words <<<"_?=$(windows_path "$1")"
  RC=0
  (cd / && timeout 100 wine "$copy" /S "${words[@]}") >>/logs/setup-wine.log 2>&1 || RC=$?
  wait_prefix
}
# Chuỗi trong mục gỡ. Đọc bằng `reg export` vì `reg query` làm mất dấu tiếng Việt.
value() {
  wine reg export "$KEY" 'C:\key.reg' /y >/dev/null 2>&1
  iconv -f UTF-16 -t UTF-8 "$WINEPREFIX/drive_c/key.reg" 2>/dev/null | tr -d '\r' | sed -n "s/^\"$1\"=\"\(.*\)\"\$/\1/p" | sed 's/\\\\/\\/g'
  rm -f "$WINEPREFIX/drive_c/key.reg"
}
no_key() { if wine reg query "$KEY" >/dev/null 2>&1; then fail "$1"; else pass "$1"; fi; }
player_data() { # chuyến đi, cài đặt và một thư mục lồng nhau như Godot hay tạo
  mkdir -p "$USER_DIR/saves" "$USER_DIR/shader_cache/a b" "$USER_DIR/logs"
  echo '{"version": 1, "values": {"graphics": "low"}}' >"$USER_DIR/settings.json"
  echo "chuyến" >"$USER_DIR/saves/trip.json"
  echo x >"$USER_DIR/shader_cache/a b/ô.bin"
}

# Bản thật cài đè bản cũ trong thư mục có sẵn file của người chơi, chạy được, rồi gỡ mà giữ dữ liệu.
real() {
  open_prefix real
  player_data
  local before; before=$(cd "$USER_DIR" && find . -type f -exec sha256sum {} +)
  mkdir -p "$GAME/ảnh"
  echo "của người chơi" | tee "$GAME/ghi chú.txt" >"$GAME/ảnh/a.jpg"
  run_setup /small/0.0.1.exe "$GAME"
  is old_version_installs "$RC $(value DisplayVersion)" "0 0.0.1"
  have old_version_has_a_file_the_new_one_dropped "$GAME/data/roads/bo-di.json"
  echo "của người chơi" >"$GAME/data/cua-toi.txt"
  run_setup /setup.exe ""
  is upgrade_installs_in_place "$RC $(value DisplayVersion)" "0 $VERSION"
  is install_location "$(value InstallLocation)" "$(windows_path "$GAME")"
  gone dropped_file_is_removed "$GAME/data/roads/bo-di.json"
  local file bad=0 n=0
  while read -r file; do
    n=$((n + 1))
    cmp -s "$GAME/$file" "/package/$file" || { bad=1; fail "same_as_zip: $file"; }
  done < <(cd /package && find . -type f)
  [[ $bad -eq 0 && $n -gt 10 ]] && pass "same_as_zip ($n file)"
  have desktop_shortcut "$DESK"
  have start_menu_shortcut "$MENU"
  if tr -d '\0' <"$DESK" | grep -qaF 'CarSML.exe'; then pass shortcut_target; else fail shortcut_target; fi
  # Cho test-installer.sh quét dữ liệu của máy dựng.
  cp "$GAME/CarSML-go-cai-dat.exe" /logs/uninstaller.exe
  local rc=0
  (cd / && timeout 200 wine "$GAME/CarSML.exe" --headless --smoke-test) >/logs/smoke-installed.log 2>&1 || rc=$?
  echo "$rc" >/logs/smoke-installed.rc
  uninstall "$GAME"
  is only_player_files_left "$(cd "$GAME" && find . -type f | sort | paste -sd' ')" "./data/cua-toi.txt ./ghi chú.txt ./ảnh/a.jpg"
  no_key registry_entry_removed
  gone desktop_shortcut_removed "$DESK"
  gone start_menu_shortcut_removed "$MENU"
  if (cd "$USER_DIR" && sha256sum --quiet -c <<<"$before"); then pass player_data_is_kept; else fail player_data_is_kept; fi
}

# Gỡ kèm xóa dữ liệu: không còn gì của game trong máy. Người chơi không lấy lối tắt Desktop, và đã tự có một cái trùng tên.
wipe() {
  open_prefix wipe
  player_data
  mkdir -p "$(dirname "$DESK")"
  echo "lối tắt của người chơi" >"$DESK"
  run_setup /small/0.0.1.exe "$GAME" /NODESKTOP
  have installed "$GAME/CarSML.exe"
  have start_menu_shortcut_only "$MENU"
  # Không có /XOADULIEU thì giữ, kể cả khi bản cài nằm trong thư mục rỗng.
  uninstall "$GAME" /XOADULIEU
  gone nothing_left_in_the_folder "$GAME"
  gone player_data_wiped_on_request "$USER_DIR"
  have folder_above_is_kept "$(dirname "$GAME")"
  no_key registry_entry_removed_with_data
  gone start_menu_shortcut_removed_with_data "$MENU"
  is own_shortcut_is_kept "$(cat "$DESK")" "lối tắt của người chơi"
}

# Những thứ có thể làm bộ gỡ xóa nhầm.
traps() {
  open_prefix traps
  # Danh sách bị sửa: dòng trỏ ra ngoài hay khớp nhiều file đều phải bị bỏ qua.
  mkdir -p "$(dirname "$GAME")"
  run_setup /small/0.0.1.exe "$GAME"
  local up; up=$(dirname "$GAME")
  mkdir -p "$WINEPREFIX/drive_c/quan-trong"
  echo giữ | tee "$up/ngoai.txt" "$GAME/cua-toi.txt" >"$WINEPREFIX/drive_c/quan-trong/a.txt"
  printf '%s\r\n' '..\ngoai.txt' 'data\..\..\ngoai.txt' 'C:\quan-trong\a.txt' '\quan-trong\a.txt' '*.txt' 'cua-to?.txt' 'data/../cua-toi.txt' >>"$GAME/CarSML-files.txt"
  # Lần tự cập nhật bị ngắt để lại bản cũ, bản mới dở dang.
  mkdir -p "$GAME/update-tmp/old/data" "$GAME/update-tmp/new"
  echo x | tee "$GAME/update-tmp/carsml-update.txt" "$GAME/update-tmp/download.zip" "$GAME/update-tmp/old/CarSML.pck" \
    "$GAME/update-tmp/old/data/update.json" "$GAME/update-tmp/new/moi.txt" "$GAME/update-tmp/placed-CarSML.pck" >"$GAME/update-tmp/state.txt"
  printf 'moi.txt\r\nCarSML-files.txt\r\n' >"$GAME/update-tmp/new/CarSML-files.txt"
  uninstall "$GAME"
  is only_the_foreign_file_is_left "$(cd "$GAME" && find . -mindepth 1 | paste -sd' ')" "./cua-toi.txt"
  is files_outside_are_untouched "$(cat "$up/ngoai.txt" "$WINEPREFIX/drive_c/quan-trong/a.txt" | paste -sd' ')" "giữ giữ"

  # Thư mục update-tmp không có dấu của game là của người chơi; mất danh sách thì bộ gỡ dùng bản đóng sẵn.
  rm -r "${GAME:?}"
  run_setup /small/0.0.1.exe "$GAME"
  mkdir "$GAME/update-tmp" && echo x >"$GAME/update-tmp/anh.jpg"
  rm "$GAME/CarSML-files.txt"
  uninstall "$GAME"
  is uninstall_without_the_list "$(cd "$GAME" && find . -type f | paste -sd' ')" "./update-tmp/anh.jpg"

  # Bộ gỡ bị chép sang thư mục khác thì không xóa gì ở đó.
  run_setup /small/0.0.1.exe "$up/khac"
  mkdir -p "$up/tai-ve/data"
  echo x >"$up/tai-ve/data/update.json"
  cp "$up/khac/CarSML-go-cai-dat.exe" "$up/tai-ve/"
  uninstall "$up/tai-ve"
  have copied_uninstaller_does_nothing "$up/tai-ve/data/update.json"
  have real_copy_is_untouched "$up/khac/CarSML.exe"
}

# Các lần bộ cài phải từ chối, và không được để lại gì.
refusals() {
  open_prefix refusals
  local up; up=$(dirname "$GAME")
  mkdir -p "$up/cua-toi/data"
  echo x >"$up/cua-toi/data/anh.jpg"
  run_setup /small/0.0.1.exe "$up/cua-toi"
  is folder_with_a_foreign_data_is_refused "$RC $(find "$up/cua-toi" -type f | wc -l)" "3 1"
  mkdir -p "$USER_DIR"
  run_setup /small/0.0.1.exe "$USER_DIR/game"
  is player_data_folder_is_refused "$RC $(find "$USER_DIR" -mindepth 1 | wc -l)" "3 0"
  # /tight chỉ có 6 MB, gói tí hon cần hơn 8 MB.
  run_setup /small/0.0.1.exe /tight/CarSML
  is full_disk_is_refused "$RC $(find /tight -mindepth 1 | wc -l)" "5 0"
  no_key refused_setup_registers_nothing

  run_setup /small/99.0.0.exe "$GAME"
  run_setup /small/0.0.1.exe ""
  is older_setup_is_refused "$RC $(value DisplayVersion)" "6 99.0.0"
  run_setup /small/99.0.0.exe "$up/noi khac"
  is second_folder_is_refused "$RC $(ls "$up/noi khac" 2>/dev/null | wc -l)" "3 0"

  # CarSML.exe của gói tí hon là ping.exe, chạy được vài chục giây.
  (cd / && exec wine "$GAME/CarSML.exe" -n 60 127.0.0.1) >/dev/null 2>&1 &
  local game=$!
  sleep 4
  run_setup /small/99.0.0.exe ""
  is running_game_blocks_setup "$RC" 4
  # `_?=` giữ bộ gỡ chạy tại chỗ nên lấy được mã thoát; như /D, nó không được có dấu nháy.
  local words; read -ra words <<<"_?=$(windows_path "$GAME")"
  RC=0
  (cd / && timeout 60 wine "$GAME/CarSML-go-cai-dat.exe" /S "${words[@]}") >/dev/null 2>&1 || RC=$?
  is running_game_blocks_uninstall "$RC $(value DisplayVersion)" "4 99.0.0"
  have running_game_keeps_its_files "$GAME/data/update.json"
  kill "$game" 2>/dev/null
}

[[ ${BASH_SOURCE[0]} == "$0" ]] || return 0
set -uo pipefail
VERSION=$1
for case in ${2:-real wipe traps refusals}; do $case & done
wait $(jobs -p)
if [[ -e /tmp/failed ]]; then echo "[SETUP] RESULT FAIL"; exit 1; fi
echo "[SETUP] RESULT PASS"
