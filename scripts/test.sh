#!/usr/bin/env bash
# Kiểm tra trên Linux: format, clippy, test lõi, build .so, mọi bài Godot headless. Bài nào bảo vệ yêu cầu nào: docs/tests.md.
#
#   scripts/test.sh                  đầy đủ: mọi bài bắt buộc
#   scripts/test.sh --quick          trong lúc sửa: bỏ các bài mô phỏng dài của lõi, Godot chỉ chạy smoke test
#   scripts/test.sh --only <bài>...  chỉ build .so rồi chạy các bài Godot đó, thí dụ --only hnhp_queue menu-buttons
source "$(dirname "$0")/lib.sh"
cd "$ROOT"
quick= only=
case ${1:-} in
  '') ;;
  --quick) quick=1 ;;
  --only) only=1; shift; (($#)) || die "--only cần tên bài: $(python3 scripts/tests/run.py names | paste -sd' ')"; python3 scripts/tests/run.py names "$@" >/dev/null ;;
  *) die "Không hiểu \"$1\", xem đầu file" ;;
esac
start_times
TIME_STEPS=1

if [[ -n $only ]]; then
  step "Build .so"
  build_linux_lib
  godot_import
  step "Bài Godot headless: $*"
  run_godot_tests "$@"
  print_times
  exit
fi

step "cargo fmt --check"
cargo fmt --all -- --check
step "cargo clippy"
cargo clippy --locked --workspace --all-targets -- -D warnings
step "Dịch test lõi"
cargo test --locked --workspace --no-run
step "Test lõi"
# Mỗi file test chạy qua run.py để đo giây CPU của nó. Bài dài nằm trong `mod long`.
runner=(--config "target.$(rustc -vV | sed -n 's/^host: //p').runner=[\"python3\", \"$ROOT/scripts/tests/run.py\", \"one\"]")
cargo "${runner[@]}" test --locked --workspace ${quick:+-- --skip long::}
step "docs/tests.md có đủ mọi bài"
cargo test --locked --workspace -- --list >"$LOG_DIR/core-tests.txt" 2>&1
python3 scripts/tests/run.py inventory "$LOG_DIR/core-tests.txt"
step "Chỉ system/frame_limit.gd được gán Engine.max_fps"
if grep -rnE 'Engine\.max_fps *= ' game --include='*.gd' --exclude-dir=dev --exclude='*_test.gd' | grep -v '^game/system/frame_limit.gd:'; then
  die "Dùng FrameLimit.ask thay cho gán Engine.max_fps"
fi
step "Tấm ảnh biển báo: chữ không cụt ở mép ô, ảnh đúng bản vẽ"
uv run -q tools/signs/draw_atlas.py --check
step "Build .so và import"
build_linux_lib
godot_import
if [[ -n $quick ]]; then
  step "Smoke test"
  run_godot_tests smoke-linux
else
  step "Mọi bài Godot headless"
  run_godot_tests
fi
print_times
