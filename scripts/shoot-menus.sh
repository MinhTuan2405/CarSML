#!/usr/bin/env bash
# Chụp mọi màn hình menu ở 1920x1080, 1280x720, 2560x1440 và cabin ở ba mức đồ họa. Cần GPU và xvfb.
# WM=<đường dẫn openbox> thì kiểm cả chế độ toàn màn hình, vì X11 cần trình quản lý cửa sổ mới làm được việc đó.
# Thiếu ảnh trong danh sách, quá giờ (SHOOT_SECONDS), có lỗi trong log hay phép kiểm FAIL thì thoát khác 0 và in rõ thiếu gì.
# Dùng: scripts/shoot-menus.sh [thư mục ảnh, mặc định .scratch/menus]
source "$(dirname "$0")/lib.sh"
out=$(realpath -m "${1:-$ROOT/.scratch/menus}")
mkdir -p "$out"
build_linux_lib
godot_import
log=$LOG_DIR/menu-shots.log
want=(menu_dang_tai huong_dan_phim can_chinh_chua_co can_chinh{,_dang_do}{,_1280,_2560} dieu_khien_{cho_phim,trung_phim} co_ban_moi dang_tai_ban_moi cap_nhat_loi
  menu_chuyen_hong {menu_file_hong,menu_co_chuyen,hoi_bo_chuyen,chon_tuyen_mot_duong,chon_tuyen,chon_tuyen_khac}{,_1280,_2560}
  luat_{2026_08_14,2026_08_15,2024_12_31,sua_doi,ap_dung}{,_1280,_2560} bien_{danh_sach,da_doi_chieu,con_mo,khong_thay}{,_1280,_2560}
  {hoc_lai,bai_dat,bai_truot}{,_1280,_2560}
  {menu_chinh,menu_chinh_f3,cai_dat,dieu_khien,dang_lai,dang_lai_f3,tam_dung}{,_1280,_2560} cabin_{low,medium,high} cau_bao_{trong_xe,o_menu} cai_dat_an_toan)
[[ -z ${WM:-} ]] || want+=(toan_man_hinh)
limit=${SHOOT_SECONDS:-600}
rc=0
# user:// riêng để không đụng cài đặt của người đang dùng máy.
export XDG_DATA_HOME HAS_WM=${WM:+1}
XDG_DATA_HOME=$(mktemp -d)
new=$(mktemp -d "$out/.moi-XXXXXX")
trap 'rm -rf "$XDG_DATA_HOME" "$new"' EXIT
timeout "$limit" xvfb-run -a -s '-screen 0 2560x1440x24' bash -c '
  if [[ -n $1 ]]; then "$1" & sleep 1; fi
  "$2" --audio-driver Dummy --path "$3" -- --menu-shot "$4"
' _ "${WM:-}" "$GODOT" "$ROOT/game" "$new" >"$log" 2>&1 || rc=$?
grep -E 'SHOT|ERROR|WARNING' "$log" || true
grep -qx '\[SHOT\] RESULT PASS' "$log" || [[ $rc -ne 0 ]] || rc=1
take_shots "$rc" "$limit" "$log" "$new" "$out" "${want[@]}"
