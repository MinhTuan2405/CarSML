#!/usr/bin/env bash
# Tầng sâu, chạy tay, không nằm trong test.sh hay build-all.sh: nhiều seed, và mật độ xe ngoài mức game dùng, để tìm ca hiếm.
#
# Khi nào: chỉ khi sửa luật chạy trong crates/core/src/traffic, một lần trước khi báo xong. Một dải seed là đủ; chọn dải chưa ai chạy (xem STATUS.md)
# rồi ghi dải đó vào báo cáo. Hỏng chỉ vì trái yêu cầu (xe chồng nhau, vượt đèn đỏ, kẹt vĩnh viễn...); xe đứng lâu mà chưa kẹt thì in "đáng xem".
#
#   scripts/test-deep.sh traffic [seed đầu]                      cả bảng DEEP của traffic_long.rs; đổi bằng SEEDS=25 THREADS=8 MIX="mạng ô_tô xe_máy người,mạng mức,..."
#   scripts/test-deep.sh one <mạng> <ô tô> <xe máy> <người> <seed>  một lượt
#   scripts/test-deep.sh one <mạng> <mức mật độ> <seed>          một lượt có người chơi lái dọc mạng (mức: data/traffic/density.toml)
#   scripts/test-deep.sh scenarios                              20 seed mỗi cách diễn ra của data/scenarios, giữa dòng xe, khoảng 40 giây; chạy khi sửa tình huống
source "$(dirname "$0")/lib.sh"
cd "$ROOT"
deep() { cargo test --locked -p carsml-core --test traffic_long "$1" -- --ignored --exact --nocapture; }
case ${1:-} in
  traffic)
    log=$LOG_DIR/deep-traffic.log
    step "Dải seed từ ${2:-100}, log: $log"
    rc=0
    { time FIRST=${2:-100} deep deep; } >"$log" 2>&1 || rc=$?
    grep -E '^\[DEEP\]|^real|^user|đáng xem|^error' "$log" || true
    [[ $rc -eq 0 ]] || die "Có lượt hỏng, xem $log"
    ;;
  scenarios) nice cargo test --locked -p carsml-core --test traffic_scenarios deep_twenty_seeds_each -- --ignored --exact --nocapture ;;
  one) (($# == 4 || $# == 6)) || die "Cần: one <mạng> (<ô tô> <xe máy> <người> | <mức>) <seed>"; ONE="${*:2}" deep one_run ;;
  *) sed -n '2,11p' "$0"; exit 2 ;;
esac
