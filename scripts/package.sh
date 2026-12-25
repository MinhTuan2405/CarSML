#!/usr/bin/env bash
# Đóng gói bản phát hành vào dist/: ZIP và bộ cài cho Windows, SHA256SUMS, RELEASE_NOTES.md. Không đưa gì lên mạng.
# Dùng: scripts/package.sh [--fps-file <file chứa số đo FPS> | --fps "<số đo>"]   (không cho thì ghi "chưa đo")
# Phần FPS phải có dòng "Cách đo: ..." nói số đo bằng cách nào, vì cùng một bản game mà hai cách đo ra số khác hẳn nhau.
# Quy ước của gói: DECISIONS.md, mục "Tự cập nhật". Thử gói: scripts/test-package.sh, nó gọi cả scripts/test-installer.sh.
source "$(dirname "$0")/lib.sh"
source "$ROOT/scripts/package/stage.sh"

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
setup=CarSML-v$version-Setup.exe
rm -rf "${stage:?}"
mkdir -p "$stage" "$dist"
rm -f "${dist:?}"/CarSML-v*-win64.zip "${dist:?}"/CarSML-v*-Setup.exe "${dist:?}/SHA256SUMS" "${dist:?}/RELEASE_NOTES.md"
stage_package "$WINDOWS_OUT" "$version" "$stage/CarSML"
"$ROOT/scripts/setup-windows-target.sh"
make_zip "$stage/CarSML" "$dist/$name" &
zip=$!
make_setup "$stage/CarSML" "$version" "$dist/$setup"
wait "$zip" || die "Không nén được ZIP"
# Bộ tự cập nhật của mọi bản đã phát hành tìm dòng theo tên ZIP nên thêm dòng khác không sao (scripts/test-update.sh --released).
(cd "$dist" && sha256sum "$name" "$setup" >SHA256SUMS)

commit=$(git rev-parse --short HEAD)
[[ -z $(git status --porcelain) ]] || commit="$commit (còn thay đổi chưa commit)"
notes=$(<scripts/release-notes.tmpl.md)
notes=${notes//@VERSION@/"$version"}
notes=${notes//@COMMIT@/"$commit"}
notes=${notes//@DATE@/"$(date +%F)"}
notes=${notes//@FPS@/"$fps"}
# Phần bộ cài nằm ở file riêng, chèn ngay trước cảnh báo SmartScreen của mẫu ghi chú.
installer=$(<scripts/package/release-notes-installer.md)
installer=${installer//@SETUP@/"$setup"}
notes=${notes/"**Cảnh báo SmartScreen:**"/"$installer"$'\n\n'"**Cảnh báo SmartScreen:**"}
[[ $notes == *"$setup"* ]] || die "scripts/release-notes.tmpl.md không còn chỗ chèn phần bộ cài"
printf '%s\n' "$notes" >"$dist/RELEASE_NOTES.md"

rm -rf "${stage:?}"
ls -l "$dist"
