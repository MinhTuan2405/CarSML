# Dựng nội dung gói, ZIP và bộ cài. Nạp bằng `source` sau scripts/lib.sh; package.sh và test-installer.sh dùng chung.

FILE_LIST=CarSML-files.txt # tên này cũng ở installer/carsml.nsi và crates/core/src/update/install.rs

# Nội dung của gói: ZIP và bộ cài chứa đúng những file này. Chỉ chép những file kể tên ở đây: file thừa trong build/windows/ (log,
# override.cfg...) không lọt vào gói.
stage_package() { # <thư mục bản Windows> <version> <thư mục đích, còn trống>
  local from=$1 version=$2 to=$3 odd log keys readme
  mkdir -p "$to"
  cp "$from"/{CarSML.exe,CarSML.pck,carsml_godot.dll,CarSML-an-toan.bat} "$ROOT/CREDITS.md" "$to/"
  odd=$(find "$from/data" ! -type d ! \( -type f \( -name '*.json' -o -name '*.toml' -o -name README.md \) \))
  [[ -z $odd ]] || die "data/ có file lạ, sửa data/ hoặc thêm loại file vào scripts/package/stage.sh: $odd"
  cp -r "$from/data" "$to/data"

  python3 -I "$ROOT/scripts/package/licenses.py" "$ROOT" "$to/LICENSES-THIRD-PARTY.txt" || die "Không ghi được file giấy phép"

  # Bảng phím lấy từ Input Map và tên phím của màn hình F1.
  log=$LOG_DIR/package-keys.log
  timeout 300 "$GODOT" --headless --path "$ROOT/game" --script "$ROOT/scripts/package/keys.gd" >"$log" 2>&1 \
    || { tail -20 "$log"; die "Không lấy được bảng phím, xem $log"; }
  keys=$(sed -n 's/^@@//p' "$log")
  grep -q 'F1' <<<"$keys" || die "Bảng phím rỗng hoặc thiếu F1, xem $log"

  readme=$(<"$ROOT/scripts/package/README-VI.tmpl.txt")
  readme=${readme//@VERSION@/"$version"}
  readme=${readme//@KEYS@/"$keys"}
  # BOM và CRLF để Notepad đọc đúng tiếng Việt.
  { printf '\xEF\xBB\xBF'; printf '%s\n' "$readme" | sed 's/$/\r/'; } >"$to/README-VI.txt"
  write_file_list "$to"
}

# Danh sách mọi file của gói, kể cả chính nó. Bộ gỡ chỉ xóa file có tên trong này nên phải đủ; nó đọc theo từng byte nên tên chỉ được dùng ASCII.
write_file_list() { # <thư mục nội dung gói>
  local list
  rm -f "${1:?}/$FILE_LIST"
  list=$(cd "$1" && { echo "$FILE_LIST"; find . -type f | sed 's|^\./||'; } | LC_ALL=C sort)
  ! LC_ALL=C grep -nE '[^A-Za-z0-9 ._/-]|\.\.' <<<"$list" || die "Tên file trong gói có ký tự mà bộ gỡ không nhận, xem dòng trên"
  sed 's|/|\\|g; s/$/\r/' <<<"$list" >"$1/$FILE_LIST"
}

make_zip() { # <thư mục nội dung gói, tên phải là CarSML> <file ZIP> [mức nén, mặc định 9]
  [[ $(basename "$1") == CarSML ]] || die "Thư mục trong ZIP phải tên CarSML"
  (cd "$(dirname "$1")" && zip -q -X "-${3:-9}" -r "$2" CarSML)
}

# Dựng bộ cài bằng NSIS trong container, ở đường dẫn trung tính.
make_setup() { # <thư mục nội dung gói> <version> <file .exe>
  local stage=$1 version=$2 out=$3 log top name
  log=$LOG_DIR/setup-$version.log
  top=$(mktemp -d)
  for name in "$stage"/*; do printf '!insertmacro CheckTop "%s"\n' "$(basename "$name")"; done >"$top/top.nsh"
  # Gói tiếng Việt của NSIS viết dấu bằng ký tự tổ hợp rời, Windows vẽ lệch dấu; đổi sang chữ dựng sẵn như mọi chữ khác của bộ cài.
  local words="/usr/share/nsis/Contrib/Language files/Vietnamese" ext
  for ext in nlf nsh; do
    docker run --rm --network none "$TOOLCHAIN_IMAGE" cat "$words.$ext" \
      | python3 -I -c 'import sys, unicodedata; sys.stdout.buffer.write(unicodedata.normalize("NFC", sys.stdin.buffer.read().decode()).encode())' >"$top/vi.$ext"
  done
  docker run --rm --network none -v "$top/vi.nlf:$words.nlf:ro" -v "$top/vi.nsh:$words.nsh:ro" \
    -v "$stage:/stage:ro" -v "$ROOT/installer:/installer:ro" -v "$top:/top:ro" -v "$(dirname "$out"):/out" \
    "$TOOLCHAIN_IMAGE" makensis -V2 -WX -INPUTCHARSET UTF8 "-DVERSION=$version" -DSTAGE=/stage "-DOUT=/out/$(basename "$out")" -DART=/installer -DTOP=/top/top.nsh \
    /installer/carsml.nsi >"$log" 2>&1 || { cat "$log"; rm -rf "${top:?}"; die "Không dựng được bộ cài"; }
  rm -rf "${top:?}"
}

# Không file nào được chứa dữ liệu của máy dựng này, lấy lúc chạy.
no_private_data() { # <file hoặc thư mục>...
  python3 -I "$ROOT/scripts/package/find_private.py" "$@" -- "$(id -un)" "$HOME" "$CARGO_HOME" "$RUSTUP_HOME" "$ROOT"
}
