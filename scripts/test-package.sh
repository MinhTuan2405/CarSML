#!/usr/bin/env bash
# Thử gói phát hành: cấu trúc ZIP, SHA256SUMS, version, rồi mở CarSML.exe từ thư mục vừa giải nén bằng Wine headless
# (smoke test và lái hết tuyến). Kèm ca âm: gói thiếu data/ và checksum sai phải bị báo FAIL.
# Dùng: scripts/test-package.sh [thư mục chứa ZIP và SHA256SUMS]   (mặc định dist/)
source "$(dirname "$0")/lib.sh"
dist=$(cd "${1:-$ROOT/dist}" 2>/dev/null && pwd) || die "Không có thư mục ${1:-dist/}, chạy scripts/package.sh trước"
cd "$ROOT"
version=$(app_version)
name=CarSML-v$version-win64.zip
work=$ROOT/.scratch/package-test
rm -rf "${work:?}"
mkdir -p "$work"

# Kiểm gói trong <thư mục> rồi giải nén vào <đích> còn trống. Mọi lỗi phải qua die: ca âm gọi hàm này trong `if`,
# ở đó `set -e` không có tác dụng.
check_package() { # <thư mục> <đích>
  local from=$1 to=$2 expected actual m f
  [[ $version == "$(config_version)" ]] || die "Version lệch: Cargo.toml $version, project.godot $(config_version)"
  [[ -f $from/$name ]] || die "Không có $name (version trong tên ZIP phải là $version)"
  [[ -f $from/SHA256SUMS ]] || die "Không có SHA256SUMS"
  grep -qE "^[0-9a-f]{64} [ *]$name\$" "$from/SHA256SUMS" || die "SHA256SUMS không có dòng cho $name"
  (cd "$from" && sha256sum -c SHA256SUMS) || die "Sai checksum"
  python3 -I - "$from/$name" <<'PY' || die "Cấu trúc ZIP sai"
import re, stat, sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as z:
    for i in z.infolist():
        parts = i.filename.rstrip("/").split("/")
        if parts[0] != "CarSML" or ".." in parts or "" in parts or "\\" in i.filename:
            sys.exit(f"Tên không hợp lệ: {i.filename}")
        if len(parts) == 2 and not re.fullmatch(r"[A-Za-z0-9 ._-]+", parts[1]):
            sys.exit(f"Tên ở tầng ngoài có ký tự lạ: {i.filename}")
        if i.compress_type not in (zipfile.ZIP_STORED, zipfile.ZIP_DEFLATED):
            sys.exit(f"Kiểu nén lạ: {i.filename}")
        if stat.S_ISLNK(i.external_attr >> 16):
            sys.exit(f"Có symlink: {i.filename}")
PY
  mkdir -p "$to" && [[ -z $(ls -A "$to") ]] || die "Thư mục giải nén $to không trống"
  unzip -q "$from/$name" -d "$to" || die "Không giải nén được"

  # Đúng danh sách file, không thiếu không thừa.
  expected=$( { printf '%s\n' CarSML.exe CarSML.pck carsml_godot.dll CarSML-an-toan.bat CREDITS.md README-VI.txt
                find data -type f; } | LC_ALL=C sort)
  actual=$(cd "$to/CarSML" && find . ! -type d | sed 's|^\./||' | LC_ALL=C sort)
  diff <(echo "$expected") <(echo "$actual") || die "Danh sách file trong ZIP sai (< cần có, > thừa)"
  for f in $expected; do [[ -s $to/CarSML/$f ]] || die "File rỗng: $f"; done
  diff -r data "$to/CarSML/data" || die "data/ trong gói khác data/ của mã nguồn"
  [[ $(head -c3 "$to/CarSML/README-VI.txt" | od -An -tx1 | tr -d ' ') == efbbbf ]] || die "README-VI.txt thiếu BOM UTF-8"
  # Xe giao thông thiếu model thì game vẽ hộp mà không báo, nên tìm tên từng model trong PCK.
  for m in $(required_models); do
    grep -qaF "models/$m.import" "$to/CarSML/CarSML.pck" || die "CarSML.pck không có model $m"
  done
}

step "Kiểm gói $name và giải nén"
check_package "$dist" "$work/unzipped"
(cd "$work/unzipped" && find . -type f -printf '%10s  %P\n' | sort -k2)
ls -l "$dist/$name"

step "Ca âm: gói hỏng phải bị báo FAIL"
expect_fail() { # <tên> <câu báo phải có>
  if (check_package "$work/$1" "$work/$1/unzipped") >"$work/$1.log" 2>&1; then die "Ca âm '$1' lại PASS"; fi
  grep -qF "$2" "$work/$1.log" || { cat "$work/$1.log"; die "Ca âm '$1' FAIL nhưng không vì '$2'"; }
  echo "Ca âm '$1': FAIL đúng ($(grep -F "$2" "$work/$1.log" | head -1))"
}
mkdir "$work/checksum" "$work/nodata"
cp "$dist/$name" "$dist/SHA256SUMS" "$work/checksum/"
# Đổi mọi chữ số của mã đúng, giữ nguyên tên file.
sed -i 'y/0123456789abcdef/123456789abcdef0/' "$work/checksum/SHA256SUMS"
sed -i "s/  .*/  $name/" "$work/checksum/SHA256SUMS"
expect_fail checksum "Sai checksum"
cp "$dist/$name" "$work/nodata/"
zip -q -d "$work/nodata/$name" 'CarSML/data/*'
(cd "$work/nodata" && sha256sum "$name" >SHA256SUMS)
expect_fail nodata "Danh sách file trong ZIP sai"

step "Mở CarSML.exe từ thư mục vừa giải nén bằng Wine: smoke test và lái hết tuyến"
"$ROOT/scripts/setup-windows-target.sh"
rm -f "${LOG_DIR:?}"/{smoke,drive}-package.{log,rc}
# Gắn thẳng thư mục vừa giải nén, đường dẫn có dấu và khoảng trắng như test-windows.sh.
docker run --rm --network none -v "$work/unzipped/CarSML:/games/Trò chơi/CarSML" -v "$LOG_DIR:/logs" "$TOOLCHAIN_IMAGE" bash -c '
  cd / && wine --version && wineboot -i >/dev/null 2>&1
  run() { # tên, giây, tham số...
    local name=$1 limit=$2 rc=0; shift 2
    timeout "$limit" wine "/games/Trò chơi/CarSML/CarSML.exe" --headless "$@" >"/logs/$name.log" 2>&1 || rc=$?
    echo "$rc" >"/logs/$name.rc"
  }
  run smoke-package 300 --smoke-test
  run drive-package 600 --fixed-fps 60 -- --drive-test route
'
for n in smoke-package drive-package; do
  [[ -f $LOG_DIR/$n.rc ]] || die "Wine không chạy được $n"
  check_result "$(<"$LOG_DIR/$n.rc")" "$LOG_DIR/$n.log"
  ! grep -E 'Chưa có model xe|Thiếu player_sedan_lod|res://models/' "$LOG_DIR/$n.log" || die "Log $n báo lỗi model"
done
rm -rf "${work:?}"
step "Gói $name: PASS"
