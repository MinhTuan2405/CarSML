#!/usr/bin/env bash
# Đo FPS trong cabin ở 1920x1080, ba gương bật, xe đang chạy. Dùng: scripts/benchmark.sh [số lần, mặc định 3] [--low-beam | --high-beam] [--small-window] [--town | --town-drive] [--at pho|duong_dan|cao_toc | --whole-route | --opening] [--quality low|medium|high] [--density <mức>] [--night]
#   --at: đo trên tuyến đang chơi, ở phố (qua hai ngã tư), đường dẫn lên và nhập cao tốc, hoặc giữa cao tốc. Không ghi thì đo ở cao tốc mẫu
#   --town: đứng ở vạch dừng của ngã tư đô thị mẫu; --town-drive: chạy 20 km/h dọc phố đó
#   --whole-route: tài xế máy lái từ ô đỗ tới đích, kèm danh sách khung hình dài và bộ nhớ (4 tới 25 phút một lần, tùy mức mật độ)
#   --opening: chỉ mở cảnh ở đầu tuyến: thời gian tới lúc lái được, bộ nhớ lúc đứng yên
#   --night: trời tối, xe do máy lái bật đèn; dùng kèm --low-beam để xe người chơi cũng bật
#   --quality: mức đồ họa, mặc định high
#   --density: mức mật độ giao thông, id trong data/traffic/density.toml, mặc định binh_thuong
# Cần GPU, xvfb và game/models/. Kết quả từng lần: .scratch/benchmark/<giờ>-<lần>.json, kèm tình trạng máy lúc đo.
# Máy không có màn hình nên khung hình đi qua Xvfb, tốn thêm khoảng 5 ms mỗi khung so với màn hình thật (đo bằng cảnh rỗng).
# Mốc 60 FPS của V01-04 tính bằng `scripts/benchmark.sh 3 --small-window`: vẫn vẽ đủ 1920x1080, thu vào cửa sổ nhỏ để bỏ khâu chép hình đó.
source "$(dirname "$0")/lib.sh"
runs=${1:-3}
out=$ROOT/.scratch/benchmark
mkdir -p "$out"
stamp=$(date +%Y%m%d-%H%M%S)

step "Chuẩn bị"
build_linux_lib
godot_import

limit=170
case " $* " in *" --whole-route "*) limit=3000 ;; esac

gpu_state() {
  nvidia-smi --query-gpu=name,utilization.gpu,memory.used,temperature.gpu --format=csv,noheader
  nvidia-smi --query-compute-apps=pid,name,used_memory --format=csv,noheader | sed 's/^/  tiến trình: /'
}

for i in $(seq "$runs"); do
  step "Lần $i/$runs"
  json=$out/$stamp-$i.json log=$out/$stamp-$i.log
  { echo "tải CPU trước khi đo: $(cut -d' ' -f1-3 /proc/loadavg) trên $(nproc) luồng"; echo "GPU trước khi đo: $(gpu_state)"; } | tee "$log"
  rc=0
  timeout "$limit" xvfb-run -a -s '-screen 0 1920x1080x24' "$GODOT" --path "$ROOT/game" --resolution 1920x1080 \
    --disable-vsync --fixed-fps 60 -- --benchmark "$json" "${@:2}" >>"$log" 2>&1 || rc=$?
  if [[ $rc -ne 0 || ! -s $json ]] || grep -q 'SCRIPT ERROR' "$log"; then tail -20 "$log"; die "Đo hỏng (mã thoát $rc), xem $log"; fi
  if [[ " $* " == *" --whole-route "* ]] && ! grep -q '"arrived": true' "$json"; then die "Chưa đi hết tuyến nên số đo thiếu phần cuối, xem $json"; fi
  cat "$json"
  echo "tải CPU sau khi đo: $(cut -d' ' -f1-3 /proc/loadavg)" | tee -a "$log"
done
echo "Kết quả: $out/$stamp-*.json"
