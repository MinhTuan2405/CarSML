#!/usr/bin/env bash
# Thử bộ cài và bộ gỡ bằng Wine headless: cài lặng, so từng file với ZIP, chạy game từ bản đã cài, cài đè, gỡ có giữ và không giữ dữ liệu, và
# các ca mà bộ gỡ không được xóa nhầm, bộ cài phải từ chối. Ca "cài rồi tự cập nhật rồi gỡ" nằm ở test-update.sh và test-package.sh.
# Dùng: scripts/test-installer.sh [thư mục có ZIP, Setup.exe, SHA256SUMS]   (không cho thì tự đóng gói từ build/windows/, thiếu model cũng được)
source "$(dirname "$0")/lib.sh"
source "$ROOT/scripts/package/stage.sh"
cd "$ROOT"
version=$(app_version)
zip=CarSML-v$version-win64.zip setup=CarSML-v$version-Setup.exe
work=$ROOT/.scratch/installer-test
rm -rf "${work:?}"
mkdir -p "$work"/{small,logs,zip}
"$ROOT/scripts/setup-windows-target.sh"

if [[ -n ${1:-} ]]; then
  dist=$(cd "$1" && pwd) || die "Không có thư mục $1"
else
  [[ -f $WINDOWS_OUT/CarSML.exe ]] || die "Chưa có CarSML.exe, chạy scripts/build-windows.sh trước"
  step "Đóng gói build/windows/"
  dist=$work/dist
  mkdir "$dist"
  stage_package "$WINDOWS_OUT" "$version" "$work/stage/CarSML"
  make_zip "$work/stage/CarSML" "$dist/$zip" 1 &
  packing=$!
  make_setup "$work/stage/CarSML" "$version" "$dist/$setup"
  wait "$packing" || die "Không nén được ZIP"
  (cd "$dist" && sha256sum "$zip" "$setup" >SHA256SUMS)
fi
for f in "$zip" "$setup" SHA256SUMS; do [[ -s $dist/$f ]] || die "Thiếu $f trong $dist"; done
grep -qE "^[0-9a-f]{64} [ *]$setup\$" "$dist/SHA256SUMS" || die "SHA256SUMS không có dòng cho $setup"
(cd "$dist" && sha256sum --quiet -c SHA256SUMS) || die "Sai checksum"
unzip -q "$dist/$zip" -d "$work/zip"

step "Gói tí hon cho các ca không cần mở game"
docker run --rm --network none "$TOOLCHAIN_IMAGE" bash -c 'cat "$(find /usr/lib -name ping.exe -path "*x86_64-windows*" | head -1)"' >"$work/ping.exe"
small_setup() { # <version> [file thêm...]
  local stage=$work/small-$1/CarSML version=$1 f; shift
  mkdir -p "$stage/data/roads"
  cp "$work/ping.exe" "$stage/CarSML.exe"
  head -c 8M /dev/urandom >"$stage/CarSML.pck"
  for f in carsml_godot.dll data/update.json "$@"; do echo "$f" >"$stage/$f"; done
  write_file_list "$stage"
  make_setup "$stage" "$version" "$work/small/$version.exe"
}
small_setup 0.0.1 data/roads/bo-di.json &
small_setup 99.0.0 &
# Ca âm của phần quét: chuỗi của máy dựng nằm trong phần đầu đã nén của bộ cài.
small_setup 0.0.2 "$(id -un).txt" &
wait
for v in 0.0.1 99.0.0 0.0.2; do [[ -s $work/small/$v.exe ]] || die "Không dựng được gói tí hon $v"; done

step "Bộ cài không mang dữ liệu của máy dựng"
no_private_data "$dist/$setup" || die "Bộ cài có đường dẫn của máy dựng"
if no_private_data "$work/small/0.0.2.exe" >"$work/leak.log"; then die "Ca âm lại PASS: bộ cài có tên tài khoản mà không bị thấy"; fi
echo "Ca âm: FAIL đúng"

step "Cài và gỡ bằng Wine"
rc=0
docker run --rm --network none --tmpfs /tight:size=6m \
  -v "$dist/$setup:/setup.exe:ro" -v "$work/zip/CarSML:/package:ro" -v "$work/small:/small:ro" -v "$work/logs:/logs" \
  -v "$ROOT/scripts/installer-cases.sh:/installer-cases.sh:ro" \
  "$TOOLCHAIN_IMAGE" bash /installer-cases.sh "$version" ${CASES:+"$CASES"} >"$LOG_DIR/installer-windows.log" 2>&1 || rc=$?
cat "$LOG_DIR/installer-windows.log"
[[ $rc -eq 0 ]] && grep -qx '\[SETUP\] RESULT PASS' "$LOG_DIR/installer-windows.log" || die "Test bộ cài FAIL, xem $work/logs"
if [[ -z ${CASES:-} || " $CASES " == *" real "* ]]; then
  check_result "$(<"$work/logs/smoke-installed.rc")" "$work/logs/smoke-installed.log" >/dev/null
  no_private_data "$work/logs/uninstaller.exe" || die "Bộ gỡ có đường dẫn của máy dựng"
fi
rm -rf "${work:?}"/{zip,small,stage,dist,small-*}
step "Bộ cài $setup: PASS"
