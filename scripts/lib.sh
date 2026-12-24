# Dùng chung cho các script; nạp bằng `source`, không chạy trực tiếp.
# Biến môi trường ghi đè được: GODOT, GODOT_TEMPLATES_TPZ, CARGO_HOME, RUSTUP_HOME.
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
export CARGO_HOME=${CARGO_HOME:-$HOME/.cargo} RUSTUP_HOME=${RUSTUP_HOME:-$HOME/.rustup}
export PATH=$CARGO_HOME/bin:$PATH

GODOT_BUILD=4.8.stable.official.6b1d9928d
GODOT_TEMPLATES=${XDG_DATA_HOME:-$HOME/.local/share}/godot/export_templates/4.8.stable
GODOT=${GODOT:-$HOME/opt/godot/Godot_v4.8-stable_linux.x86_64}
GODOT_TEMPLATES_TPZ=${GODOT_TEMPLATES_TPZ:-$HOME/opt/dl/Godot_v4.8-stable_export_templates.tpz}
WINDOWS_TARGET=x86_64-pc-windows-gnu
WINDOWS_OUT=$ROOT/build/windows
# Tag theo nội dung Dockerfile: sửa Dockerfile là tự dựng image mới.
TOOLCHAIN_IMAGE=carsml-toolchain:$(sha256sum "$ROOT/scripts/docker/Dockerfile" | cut -c1-12)
LOG_DIR=$ROOT/.scratch/logs
mkdir -p "$LOG_DIR"

step() { printf '\n==> %s\n' "$*"; }
die() { printf 'LỖI: %s\n' "$*" >&2; exit 1; }

app_version() { sed -n 's/^version = "\(.*\)"/\1/p' "$ROOT/Cargo.toml" | head -1; }
config_version() { sed -n 's/^config\/version="\(.*\)"/\1/p' "$ROOT/game/project.godot"; }

# Model mà game tải lúc chạy: đường dẫn viết trong script của game và tên xe giao thông trong dữ liệu tuyến.
required_models() {
  {
    grep -rhoE --include='*.gd' 'res://models/[A-Za-z0-9_]+\.glb' "$ROOT/game" | sed 's|.*/||'
    grep -hoE '"model": *"[A-Za-z0-9_]+"' "$ROOT"/data/roads/*.json | sed 's/.*: *"\(.*\)"/\1.glb/'
  } | sort -u
}

require_models() {
  local m missing=()
  for m in $(required_models); do
    [[ -s $ROOT/game/models/$m ]] || missing+=("$m")
  done
  ((${#missing[@]} == 0)) || die "Thiếu model trong game/models/: ${missing[*]}. Chạy tools/build_models.sh rồi thử lại."
}

# Dấu vân tay của mọi thứ đi vào bản Windows, để biết build/windows/ còn đúng với mã nguồn không.
source_fingerprint() {
  (cd "$ROOT" && find Cargo.toml Cargo.lock rust-toolchain.toml crates data game scripts/build-windows.sh scripts/lib.sh \
    \( -path game/bin -o -path game/.godot \) -prune -o -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum | sha256sum | cut -d' ' -f1)
}

# Dựng bản Windows mang version khác từ bản sao mã nguồn, để thử tự cập nhật. Không chép game/models/.
build_other_version() { # <version> <thư mục chứa bản sao> <log>; bản dựng ra ở <thư mục>/build/windows
  local version=$1 src=$2 old
  mkdir -p "$src"
  (cd "$ROOT" && git ls-files -z --cached --others --exclude-standard -- . ':!tickets' | xargs -0 cp --parents -t "$src")
  old=$(app_version)
  sed -i "s/^version = \"$old\"/version = \"$version\"/" "$src/Cargo.toml"
  sed -i "s|^config/version=.*|config/version=\"$version\"|" "$src/game/project.godot"
  sed -i "/^name = \"carsml-/{n;s/\"$old\"/\"$version\"/}" "$src/Cargo.lock"
  CARGO_TARGET_DIR=$ROOT/target WINDOWS_TARGET_DIR=$ROOT/target/windows "$src/scripts/build-windows.sh" --allow-missing-models \
    >"$3" 2>&1 || { tail -40 "$3"; die "Không dựng được bản $version"; }
}

# release.json của máy chủ giả cho ZIP và SHA256SUMS đã có trong <thư mục>.
write_release() { # <thư mục> <version>
  local name=CarSML-v$2-win64.zip
  cat >"$1/release.json" <<JSON
{"tag_name": "v$2", "draft": false, "prerelease": false, "body": "## Bản thử\n- Kiểm tra tự cập nhật", "assets": [
  {"name": "$name", "size": $(stat -c %s "$1/$name"), "browser_download_url": "BASE/dl/$name"},
  {"name": "SHA256SUMS", "size": $(stat -c %s "$1/SHA256SUMS"), "browser_download_url": "BASE/dl/SHA256SUMS"}]}
JSON
}

# Editor Godot trên Linux nạp .so này khi import, nên bản Windows cũng cần nó.
build_linux_lib() {
  (cd "$ROOT" && cargo build --locked -p carsml-godot)
  mkdir -p "$ROOT/game/bin"
  # Chép ra file tạm rồi đổi tên: ghi đè thẳng lên .so mà một Godot khác đang mở thì tiến trình đó sập.
  local so=$ROOT/game/bin/libcarsml_godot.so
  cp "${CARGO_TARGET_DIR:-$ROOT/target}/debug/libcarsml_godot.so" "$so.new"
  mv -f "$so.new" "$so"
}

# Clone mới chưa có .godot/, phải import trước khi chạy hoặc xuất bản.
godot_import() {
  local log=$LOG_DIR/import.log
  timeout 300 "$GODOT" --headless --path "$ROOT/game" --import >"$log" 2>&1 \
    || { tail -40 "$log"; die "Godot import hỏng, xem $log"; }
  if grep -E 'SCRIPT ERROR|Parse Error|GDExtension.*(not found|failed)|Can.t open dynamic library' "$log"; then
    die "Godot import có lỗi, xem $log"
  fi
}

# Log của game mở bình thường kèm --print-fps: nó đứng ở menu chính nên không giây nào vượt MENU_FPS của ui/shell.gd.
# FPS lúc lái do bài `--menu-test fps` đo.
check_frame_limit() { # <log>
  local limit fps
  limit=$(sed -n 's/^const MENU_FPS := //p' "$ROOT/game/ui/shell.gd")
  fps=$(tr -d '\r' <"$1" | sed -n 's/^Project FPS: \([0-9]*\).*/\1/p' | sort -n | tail -1)
  if [[ -z $limit || -z $fps ]] || ((fps > limit + 1)) || grep -q 'SCRIPT ERROR' "$1"; then
    tail -30 "$1"; die "Giới hạn FPS FAIL: cao nhất ${fps:-không đo được}, giới hạn ${limit:-không có}, xem $1"
  fi
  echo "Game thường: cao nhất $fps FPS, giới hạn $limit"
}

# Đọc log của smoke test hoặc test lái: cần dòng RESULT PASS, mã thoát 0 và không có lỗi script.
check_result() { # <mã thoát> <log>
  cat "$2"
  if [[ $1 -ne 0 ]] || ! tr -d '\r' <"$2" | grep -qE '^\[(SMOKE|DRIVE|MENU)\] RESULT PASS$' || grep -q 'SCRIPT ERROR' "$2"; then
    die "Test FAIL (mã thoát $1), xem $2"
  fi
}
