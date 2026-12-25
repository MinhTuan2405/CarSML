#!/usr/bin/env bash
# Mở và rời cảnh lái nhiều lượt trong lúc luồng phụ còn đang dựng (V04-10). Chạy tay, không nằm trong test.sh.
#   scripts/test-open-leave.sh [số lượt, mặc định 200] [số tiến trình cùng lúc, mặc định 1]
# CORES: số lõi mỗi tiến trình được dùng, mặc định 4. Mỗi tiến trình tới 4 GB RAM; máy dùng chung thì chạy qua `flock /tmp/carsml-test.lock`. Log: .scratch/logs/open-leave-<n>.log. Sập, FAIL hay có ERROR, WARNING lạ thì thoát 1.
source "$(dirname "$0")/lib.sh"
total=${1:-200} jobs=${2:-1} cores=${CORES:-4}
[[ -f $ROOT/game/bin/libcarsml_godot.so ]] || die "Chưa có libcarsml_godot.so, chạy scripts/test.sh --quick trước"
rm -f "$LOG_DIR"/open-leave-*.log
users=$(mktemp -d)
trap 'rm -rf "${users:?}"' EXIT
echo "Bắt đầu $(date '+%F %T'), $(uptime)"
pids=()
for ((n = 0; n < jobs; n++)); do
  first=$((total * n / jobs)) next=$((total * (n + 1) / jobs))
  FIRST=$first ROUNDS=$((next - first)) XDG_DATA_HOME=$users/$n timeout 3000 \
    nice -n 15 taskset -c "$((n * cores % $(nproc)))-$(((n * cores + cores - 1) % $(nproc)))" "$GODOT" --headless --fixed-fps 60 --path "$ROOT/game" -- --drive-test open_leave >"$LOG_DIR/open-leave-$n.log" 2>&1 &
  pids+=($!)
done
bad=0
for n in "${!pids[@]}"; do
  rc=0; wait "${pids[$n]}" || rc=$?
  log=$LOG_DIR/open-leave-$n.log
  if ! (check_result "$rc" "$log" >/dev/null); then bad=1; tail -30 "$log"; fi
  echo "tiến trình $n: thoát $rc, $(grep -c '^\[DRIVE\] lượt ' "$log" || true) lượt, $(grep '^\[DRIVE\] đã mở' "$log" || echo 'không chạy hết')"
done
echo "Xong $(date '+%F %T'), $(uptime)"
echo "Tổng: $(cat "$LOG_DIR"/open-leave-*.log | grep -c '^\[DRIVE\] lượt ') lượt trên $total, $(cat "$LOG_DIR"/open-leave-*.log | grep -c 'signal 11\|caller thread' || true) dòng sập hoặc lỗi luồng"
[[ $bad -eq 0 ]] || die "Có tiến trình hỏng"
echo PASS
