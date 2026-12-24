#!/usr/bin/env bash
# Thử gói phát hành: cấu trúc ZIP, SHA256SUMS, version, rồi mở CarSML.exe từ thư mục vừa giải nén bằng Wine headless
# (smoke test và lái hết tuyến); rồi cho một bản version thấp hơn tự cập nhật lên đúng ZIP đó. Kèm ca âm: gói thiếu data/ và checksum sai phải bị báo FAIL.
# Dùng: scripts/test-package.sh [thư mục chứa ZIP và SHA256SUMS]   (mặc định dist/)
source "$(dirname "$0")/lib.sh"
dist=$(cd "${1:-$ROOT/dist}" 2>/dev/null && pwd) || die "Không có thư mục ${1:-dist/}, chạy scripts/package.sh trước"
cd "$ROOT"
version=$(app_version)
name=CarSML-v$version-win64.zip
work=$ROOT/.scratch/package-test
rm -rf "${work:?}"
mkdir -p "$work"

# Không file nào trong gói được chứa dữ liệu của máy dựng này, lấy lúc chạy: tên tài khoản ở bất kỳ dạng nào, và HOME,
# CARGO_HOME, RUSTUP_HOME, gốc repo, cả dạng đã đổi mọi ký tự không phải chữ, số thành _ (tên ký hiệu trong DLL). Không phân biệt
# hoa thường. Đường dẫn của máy khác (CarSML.exe là export template của Godot, có /home/runner) không tính.
check_paths() { # <thư mục đã giải nén>
  python3 -I - "$1" "$(id -un)" "$HOME" "$CARGO_HOME" "$RUSTUP_HOME" "$ROOT" <<'PY'
import os, re, sys
top, user, *dirs = sys.argv[1:]
# Trùng đúng đường dẫn trung tính của scripts/lib.sh và build-windows.sh thì không phải dữ liệu riêng.
neutral = ("", "/", "/home/build", "/cargo", "/rustup", "/carsml")
needles = [d.encode() for d in dirs if d not in neutral]
needles += [re.sub(rb"[^0-9A-Za-z]", b"_", d) for d in needles]
# Tên chung thì có sẵn trong nhiều file; HOME vẫn được tìm ở trên.
if user.lower() not in ("build", "runner", "root", "user", "admin"):
    needles.append(user.encode())
patterns = [re.compile(re.escape(n), re.IGNORECASE) for n in needles]
bad = 0
for folder, _, files in os.walk(top):
    for name in files:
        path = os.path.join(folder, name)
        with open(path, "rb") as f:
            data = f.read()
        hits = {m.start() for p in patterns for m in p.finditer(data)}
        if hits:
            bad += 1
            print(f"FAIL đường dẫn máy dựng: {os.path.relpath(path, top)}: {len(hits)} chuỗi")
if bad:
    sys.exit(1)
print("PASS đường dẫn máy dựng: không file nào trong gói chứa")
PY
}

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
  check_paths "$to" || die "Gói có đường dẫn của máy dựng"

  # Đúng danh sách file, không thiếu không thừa.
  expected=$( { printf '%s\n' CarSML.exe CarSML.pck carsml_godot.dll CarSML-an-toan.bat CREDITS.md README-VI.txt \
                  LICENSES-THIRD-PARTY.txt
                find data -type f; } | LC_ALL=C sort)
  actual=$(cd "$to/CarSML" && find . ! -type d | sed 's|^\./||' | LC_ALL=C sort)
  diff <(echo "$expected") <(echo "$actual") || die "Danh sách file trong ZIP sai (< cần có, > thừa)"
  for f in $expected; do [[ -s $to/CarSML/$f ]] || die "File rỗng: $f"; done
  diff -r data "$to/CarSML/data" || die "data/ trong gói khác data/ của mã nguồn"
  [[ $(head -c3 "$to/CarSML/README-VI.txt" | od -An -tx1 | tr -d ' ') == efbbbf ]] || die "README-VI.txt thiếu BOM UTF-8"
  local licenses=$to/CarSML/LICENSES-THIRD-PARTY.txt direct
  # Tên các crate mà hai crate của game khai báo trực tiếp và có nằm trong DLL.
  direct=$(cargo tree --locked --offline -p carsml-godot -p carsml-core --target "$WINDOWS_TARGET" -e normal,no-proc-macro \
    --depth 1 --prefix none --format '{p}' | awk '!/^carsml-/ && NF {print $1}' | sort -u) || die "Không đọc được danh sách crate"
  [[ -n $direct ]] || die "Danh sách crate trực tiếp rỗng"
  grep -q 'Godot Engine contributors' "$licenses" || die "File giấy phép thiếu Godot"
  grep -q 'gdext' "$licenses" || die "File giấy phép thiếu gdext"
  grep -q '^Copyright 2021 The Be Vietnam Pro Project Authors' "$licenses" || die "File giấy phép thiếu dòng bản quyền của phông"
  grep -q '^SIL OPEN FONT LICENSE' "$licenses" || die "File giấy phép thiếu nguyên văn OFL 1.1"
  for m in $direct; do
    grep -qE "^$m [0-9]" "$licenses" || die "File giấy phép thiếu crate $m"
  done
  grep -q 'LICENSES-THIRD-PARTY.txt' "$to/CarSML/README-VI.txt" || die "README-VI.txt không nhắc file giấy phép"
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
# DLL mang dữ liệu của máy dựng: đường dẫn home dạng Linux và Windows; tên ký hiệu thư viện import theo đường dẫn target.
leak_case() { # <tên ca> <chuỗi chèn vào DLL>...
  local case=$work/$1; shift
  mkdir -p "$case/add/CarSML"
  cp "$work/unzipped/CarSML/carsml_godot.dll" "$case/add/CarSML/"
  printf '\0%s' "$@" >>"$case/add/CarSML/carsml_godot.dll"
  cp "$dist/$name" "$case/"
  (cd "$case/add" && zip -q "../$name" CarSML/carsml_godot.dll)
  (cd "$case" && sha256sum "$name" >SHA256SUMS)
  expect_fail "$(basename "$case")" "FAIL đường dẫn máy dựng: CarSML/carsml_godot.dll: "
}
leak_case leak "$HOME/.cargo/registry/src/lib.rs" "C:\\Users\\$(id -un)\\lib.rs"
leak_case leak_symbol "_head_$(printf %s "$ROOT" | tr -c 'A-Za-z0-9' _)_target_windows_release_build_out_rustcAbc123"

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

# Gói thật làm bản mới cho trình tự cập nhật. Bản cũ dựng như test-update.sh, với version thấp hơn.
OLD_VERSION=0.0.1
[[ $version != "$OLD_VERSION" ]] || die "Cần version cũ thấp hơn $version"
step "Bản $OLD_VERSION tự cập nhật lên $name"
build_other_version "$OLD_VERSION" "$work/old-src" "$LOG_DIR/package-old-build.log"
old=$work/old-src/build/windows
# Bỏ file .bat ở bản cũ để thấy bản cập nhật thêm nó vào; LICENSES-THIRD-PARTY.txt thì bản cũ vốn không có.
rm -f "${old:?}/CarSML-an-toan.bat"
[[ ! -e $old/LICENSES-THIRD-PARTY.txt ]] || die "Bản cũ đã có file giấy phép"
releases=$work/releases
mkdir -p "$releases/ok" "$work/update-logs"
cp "$dist/$name" "$dist/SHA256SUMS" "$releases/ok/"
unzip -q "$dist/$name" -d "$releases/ok"
write_release "$releases/ok" "$version"
rc=0
docker run --rm --network none -e PLAY_LIMIT=900 \
  -v "$old:/old:ro" -v "$releases:/releases:ro" -v "$work/update-logs:/logs" \
  -v "$ROOT/scripts/update-cases.sh:/cases.sh:ro" -v "$ROOT/crates/core/src/update/apply.cmd:/apply.cmd:ro" \
  "$TOOLCHAIN_IMAGE" bash /cases.sh "$OLD_VERSION" "$version" update_ok >"$LOG_DIR/update-package.log" 2>&1 || rc=$?
cat "$LOG_DIR/update-package.log"
# Chạy một ca thì cases.sh không in dòng RESULT tổng.
if [[ $rc -ne 0 ]] || grep -q '^\[UPDATE\] FAIL' "$LOG_DIR/update-package.log"; then die "Cập nhật lên gói thật FAIL"; fi
for f in new_version_reopened replaced_CarSML-an-toan.bat replaced_LICENSES-THIRD-PARTY.txt new_version_smoke_test; do
  grep -qxF "[UPDATE] PASS $f" "$LOG_DIR/update-package.log" || die "Cập nhật lên gói thật thiếu bước $f"
done
rm -rf "${work:?}"
step "Gói $name: PASS"
