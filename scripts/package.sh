#!/usr/bin/env bash
# Đóng gói bản phát hành vào dist/: ZIP cho Windows, SHA256SUMS, RELEASE_NOTES.md. Không đưa gì lên mạng.
# Dùng: scripts/package.sh [--fps-file <file chứa số đo FPS> | --fps "<số đo>"]   (không cho thì ghi "chưa đo")
# Phần FPS phải có dòng "Cách đo: ..." nói số đo bằng cách nào, vì cùng một bản game mà hai cách đo ra số khác hẳn nhau.
# Quy ước của gói: DECISIONS.md, mục "Tự cập nhật". Thử gói: scripts/test-package.sh.
source "$(dirname "$0")/lib.sh"

fps="chưa đo"
while (($#)); do
  case $1 in
    --fps-file)
      [[ -s ${2:-} ]] || die "--fps-file cần một file có nội dung"
      fps=$(sed '1s/^\xEF\xBB\xBF//; s/\r$//' "$2"); shift 2 ;;
    --fps) [[ -n ${2:-} ]] || die "--fps cần số đo"; fps=$2; shift 2 ;;
    *) die "Không hiểu tham số $1" ;;
  esac
done
[[ $fps == "chưa đo" ]] || grep -qE 'Cách đo: *[^ ]' <<<"$fps" || die "Phần FPS thiếu dòng \"Cách đo: ...\" (ví dụ: benchmark.sh 3 --small-window, máy nào, commit nào)"
cd "$ROOT"

version=$(app_version)
[[ -n $version && $version == "$(config_version)" ]] \
  || die "Version lệch: Cargo.toml '$version', game/project.godot '$(config_version)'"
# Gói phát hành luôn đòi đủ model, kể cả khi build/windows/ đã có sẵn.
require_models

fresh() {
  local f
  for f in CarSML.exe CarSML.pck carsml_godot.dll CarSML-an-toan.bat; do
    [[ -s $WINDOWS_OUT/$f ]] || return 1
  done
  [[ -d $WINDOWS_OUT/data && -f $WINDOWS_OUT.stamp && $(<"$WINDOWS_OUT.stamp") == "$(source_fingerprint)" ]]
}
if fresh; then
  step "Dùng lại build/windows/ (khớp mã nguồn hiện tại)"
else
  "$ROOT/scripts/build-windows.sh"
fi

step "Đóng gói v$version"
dist=$ROOT/dist
name=CarSML-v$version-win64.zip
stage=$ROOT/.scratch/package
rm -rf "${stage:?}"
mkdir -p "$stage/CarSML" "$dist"
rm -f "${dist:?}"/CarSML-v*-win64.zip "${dist:?}/SHA256SUMS" "${dist:?}/RELEASE_NOTES.md"

# Chỉ chép những file kể tên ở đây: file thừa trong build/windows/ (log, override.cfg...) không lọt vào gói.
cp "$WINDOWS_OUT"/{CarSML.exe,CarSML.pck,carsml_godot.dll,CarSML-an-toan.bat} CREDITS.md "$stage/CarSML/"
odd=$(find "$WINDOWS_OUT/data" ! -type d ! \( -type f \( -name '*.json' -o -name '*.toml' -o -name README.md \) \))
[[ -z $odd ]] || die "data/ có file lạ, sửa data/ hoặc thêm loại file vào package.sh: $odd"
cp -r "$WINDOWS_OUT/data" "$stage/CarSML/data"

python3 -I scripts/package/licenses.py "$ROOT" "$stage/CarSML/LICENSES-THIRD-PARTY.txt" || die "Không ghi được file giấy phép"

# Bảng phím lấy từ Input Map và tên phím của màn hình F1.
log=$LOG_DIR/package-keys.log
timeout 300 "$GODOT" --headless --path game --script "$ROOT/scripts/package/keys.gd" >"$log" 2>&1 \
  || { tail -20 "$log"; die "Không lấy được bảng phím, xem $log"; }
keys=$(sed -n 's/^@@//p' "$log")
grep -q 'F1' <<<"$keys" || die "Bảng phím rỗng hoặc thiếu F1, xem $log"

readme=$(<scripts/package/README-VI.tmpl.txt)
readme=${readme//@VERSION@/"$version"}
readme=${readme//@KEYS@/"$keys"}
# BOM và CRLF để Notepad đọc đúng tiếng Việt.
{ printf '\xEF\xBB\xBF'; printf '%s\n' "$readme" | sed 's/$/\r/'; } >"$stage/CarSML/README-VI.txt"

(cd "$stage" && zip -q -X -9 -r "$dist/$name" CarSML)
(cd "$dist" && sha256sum "$name" >SHA256SUMS)

commit=$(git rev-parse --short HEAD)
[[ -z $(git status --porcelain) ]] || commit="$commit (còn thay đổi chưa commit)"
notes=$(<scripts/release-notes.tmpl.md)
notes=${notes//@VERSION@/"$version"}
notes=${notes//@COMMIT@/"$commit"}
notes=${notes//@DATE@/"$(date +%F)"}
notes=${notes//@FPS@/"$fps"}
printf '%s\n' "$notes" >"$dist/RELEASE_NOTES.md"

rm -rf "${stage:?}"
ls -l "$dist"
