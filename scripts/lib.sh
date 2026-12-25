# Dùng chung cho các script; nạp bằng `source`, không chạy trực tiếp.
# Biến môi trường ghi đè được: GODOT, GODOT_TEMPLATES_TPZ, CARGO_HOME, RUSTUP_HOME.
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
export CARGO_HOME=${CARGO_HOME:-$HOME/.cargo} RUSTUP_HOME=${RUSTUP_HOME:-$HOME/.rustup}
export PATH=$CARGO_HOME/bin:$PATH

# Cho bản .so dựng ngoài máy (DLL dựng trong container ở đường dẫn trung tính, xem build-windows.sh).
# rustc ghi đường dẫn file nguồn vào thông báo panic và thông tin debug, nên mọi lần dựng đều đổi đường dẫn máy dựng thành
# đường dẫn chung. Nhiều quy tắc cùng khớp thì quy tắc đứng sau thắng. Dùng CARGO_ENCODED_RUSTFLAGS để đường dẫn có
# khoảng trắng không bị tách; nó che RUSTFLAGS nên chép RUSTFLAGS vào cuối.
rust_flags=()
remap_path() { [[ -z $1 || $1 == / ]] || rust_flags+=("--remap-path-prefix=$1=$2"); }
remap_path "$HOME" /home/build
remap_path "$RUSTUP_HOME" /rustup
remap_path "$CARGO_HOME" /cargo
remap_path "$ROOT" /carsml
# Mã sinh ra (OUT_DIR) nằm trong thư mục target, có thể ở ngoài repo.
remap_path "${CARGO_TARGET_DIR:-}" /carsml/target
read -ra extra_flags <<<"${RUSTFLAGS:-}"
rust_flags+=(${extra_flags[@]+"${extra_flags[@]}"})
CARGO_ENCODED_RUSTFLAGS=$(IFS=$'\x1f'; echo "${rust_flags[*]}")
export CARGO_ENCODED_RUSTFLAGS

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

step() {
  end_step
  printf '\n==> %s\n' "$*"
  [[ -z ${TIME_STEPS:-} ]] || STEP=$* STEP_AT=$(now)
}

# Giờ giấc. build-all.sh và test.sh ghi thời gian từng phần vào $TIMES rồi script ngoài cùng in bảng (`print_times`). Script đặt TIME_STEPS=1 thì mỗi
# `step` là một phần; `timed` đo cả một script con. Giây CPU không gồm việc trong container docker.
start_times() { # script ngoài cùng tạo file, script được nó gọi thì dùng chung
  [[ -z ${TIMES:-} ]] || return 0
  export TIMES=$LOG_DIR/times.tsv
  : >"$TIMES"
  OWNS_TIMES=1
}
# Giây đồng hồ và giây CPU của mọi tiến trình con đã xong.
now() { awk -v wall="$EPOCHREALTIME" '{ print wall, ($16 + $17) / 100 }' "/proc/$$/stat"; }
record_time() { # <loại> <tên> <lúc bắt đầu, từ now>
  awk -v kind="$1" -v name="$2" -v a="$3" -v b="$(now)" 'BEGIN { split(a, x, " "); split(b, y, " ")
    printf "%s\t%s\t%.1f\t%.1f\t0\n", kind, name, y[1] - x[1], y[2] - x[2] }' >>"$TIMES"
}
end_step() {
  [[ -n ${STEP:-} ]] || return 0
  record_time step "$STEP" "$STEP_AT"
  STEP=
}
timed() { # <tên> <lệnh...>
  local name=$1 at; at=$(now); shift
  "$@"
  record_time script "$name" "$at"
}
print_times() {
  [[ -n ${OWNS_TIMES:-} ]] || return 0
  step "Thời gian (tải máy lúc xong: $(cut -d' ' -f1-3 /proc/loadavg))"
  python3 "$ROOT/scripts/tests/run.py" report | tee "$LOG_DIR/times.txt"
}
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

# release.json của máy chủ giả cho ZIP, SHA256SUMS và bộ cài (nếu có) trong <thư mục>.
write_release() { # <thư mục> <version>
  local name=CarSML-v$2-win64.zip setup=CarSML-v$2-Setup.exe extra=
  [[ ! -f $1/$setup ]] || extra="{\"name\": \"$setup\", \"size\": $(stat -c %s "$1/$setup"), \"browser_download_url\": \"BASE/dl/$setup\"},"
  cat >"$1/release.json" <<JSON
{"tag_name": "v$2", "draft": false, "prerelease": false, "body": "## Bản thử\n- Kiểm tra tự cập nhật", "assets": [$extra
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
  if [[ -z $limit || -z $fps ]] || ((fps > limit + 1)) || odd_warnings "$1"; then
    tail -30 "$1"; die "Giới hạn FPS FAIL: cao nhất ${fps:-không đo được}, giới hạn ${limit:-không có}, xem $1"
  fi
  echo "Game thường: cao nhất $fps FPS, giới hạn $limit"
}

# Dòng cảnh báo mà bài thử cố ý gây ra (ca âm), theo tên log. Thêm ca âm mới thì thêm ở đây.
expected_warnings() { # <log>
  case $(basename "$1") in
    menu-broken.log | menu-broken-windows.log) echo 'WARNING: File hỏng: (settings|seat)\.json, (dùng bản dự phòng|về mặc định)' ;;
    menu-controls.log) echo 'WARNING: File hỏng: controls\.json, (dùng bản dự phòng|về mặc định)' ;;
    menu-trip_back.log | drive-trip.log) echo 'WARNING: File hỏng: trip\.json, dùng bản dự phòng' ;;
    menu-damaged.log) echo 'WARNING: File hỏng: (settings|controls|wheels|seat|trip)\.json, (dùng bản dự phòng|về mặc định)' ;;
  esac
  # Clone mới chưa dựng model, và bản Windows xuất với --allow-missing-models.
  [[ -s $ROOT/game/models/player_sedan.glb ]] || echo 'WARNING: Chưa có model xe, chạy tools/build_models\.sh'
}

# In log, dòng cảnh báo cố ý thì ghi thêm [MONG ĐỢI] ở đầu.
show_log() { # <log>
  local e args=()
  while read -r e; do args+=(-e "s#^$e#[MONG ĐỢI] &#"); done < <(expected_warnings "$1")
  sed -E -e 's/\r$//' "${args[@]}" "$1"
}

# Các dòng ERROR, WARNING không mong đợi của log; không có thì trả mã 1.
odd_warnings() { # <log>
  show_log "$1" | grep -v '^\[MONG ĐỢI\]' | grep -aE '(^|[^A-Z_])(ERROR|WARNING):'
}

# Đọc log của smoke test hoặc test lái: cần dòng RESULT PASS, mã thoát 0, không có lỗi script và không có cảnh báo lạ.
check_result() { # <mã thoát> <log>
  show_log "$2"
  if odd_warnings "$2" >/dev/null; then die "Có ERROR hoặc WARNING không mong đợi trong $2: $(odd_warnings "$2" | sort -u | head -5)"; fi
  if [[ $1 -ne 0 ]] || ! tr -d '\r' <"$2" | grep -qE '^\[(SMOKE|DRIVE|MENU|AUDIO)\] RESULT PASS$' || grep -q 'SCRIPT ERROR' "$2"; then
    die "Test FAIL (mã thoát $1), xem $2"
  fi
}

# Chạy các bài trong scripts/tests/godot.txt (không ghi tên là tất cả) rồi chấm từng log. Mỗi bài một dòng, bài hỏng thì in cả log.
run_godot_tests() { # [tên bài...]
  local names name rc out bad=() users
  names=$(python3 "$ROOT/scripts/tests/run.py" names "$@") || return 1
  # user:// của mỗi bài nằm ở thư mục tạm, không đụng cài đặt của người đang dùng máy.
  users=$(mktemp -d)
  for name in $names; do rm -f "$LOG_DIR/$name".{log,rc}; done
  rc=0
  GODOT=$GODOT LOG_DIR=$LOG_DIR TEST_USERS=$users python3 "$ROOT/scripts/tests/run.py" godot "$@" || rc=$?
  rm -rf "${users:?}"
  [[ $rc -eq 0 ]] || die "Không chạy hết được các bài Godot"
  for name in $names; do
    rc=$(cat "$LOG_DIR/$name.rc")
    if [[ $name == plain-game ]]; then
      out=$([[ $rc -eq 0 ]] || die "Game thường thoát với mã $rc"; check_frame_limit "$LOG_DIR/$name.log") 2>&1 && echo "PASS $name: $out" && continue
    else
      out=$(check_result "$rc" "$LOG_DIR/$name.log" 2>&1) && echo "PASS $name" && continue
    fi
    printf '%s\n' "$out"
    bad+=("$name")
  done
  ((${#bad[@]} == 0)) || die "Bài Godot không đạt: ${bad[*]}. Chạy lại riêng: scripts/test.sh --only ${bad[*]}"
}

# Nhận ảnh vừa chụp ở <mới> vào <đích>: phải đủ và đúng danh sách, game thoát 0, log không có lỗi. In mọi lý do hỏng rồi mới thoát.
# Ảnh cũ cùng tên ở <đích> bị xóa trước, để ảnh lần trước không bị tưởng là ảnh lần này.
take_shots() { # <mã thoát> <giới hạn giây> <log> <mới> <đích> <tên ảnh không đuôi>...
  local rc=$1 limit=$2 log=$3 new=$4 out=$5 n f bad=() missing=() extra=(); shift 5
  for n in "$@"; do
    rm -f "$out/$n.png"
    # Bị cắt giữa lúc ghi thì file có đó mà cụt: ảnh PNG trọn vẹn kết thúc bằng khối IEND.
    if [[ -s $new/$n.png && $(tail -c 8 "$new/$n.png" | od -An -tx1 | tr -d ' \n') == 49454e44ae426082 ]]; then
      mv "$new/$n.png" "$out/$n.png"
    else
      missing+=("$n")
    fi
  done
  for f in "$new"/*.png; do
    [[ ! -e $f ]] || case " $* " in *" $(basename "$f" .png) "*) ;; *) extra+=("$(basename "$f" .png)"); mv "$f" "$out/" ;; esac
  done
  case $rc in
    0) ;;
    124) bad+=("bị cắt vì quá $limit giây") ;;
    *) bad+=("game thoát với mã $rc") ;;
  esac
  if grep -qE '(^|[^A-Z])ERROR:' "$log"; then bad+=("log có lỗi: $(grep -E '(^|[^A-Z])ERROR:' "$log" | sort -u | head -3 | paste -sd'|')"); fi
  ((${#missing[@]} == 0)) || bad+=("thiếu ${#missing[@]}/$# ảnh: ${missing[*]}")
  ((${#extra[@]} == 0)) || bad+=("có ảnh ngoài danh sách: ${extra[*]}")
  if ((${#bad[@]})); then
    printf 'HỎNG: %s\n' "${bad[@]}" >&2
    die "Chụp ảnh không đạt, xem $log"
  fi
  echo "Đủ $# ảnh: $out"
}
