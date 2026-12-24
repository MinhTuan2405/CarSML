#!/usr/bin/env bash
# Chạy cảnh thu thử (headless, không cần loa) rồi phân tích bản thu. Dùng: tools/record_car_audio.sh [gearbox]
#   không ghi gì: máy, lốp, gió, 37 giây; kết quả ở .scratch/V01-10/
#   gearbox     : vào số, rít số, chết máy, đề lại, cần số tự động, 20 giây; kết quả ở .scratch/V02-07/audio/
# Có *.wav, state.csv hoặc events.csv, spectrogram.png. Chạy scripts/test.sh trước để có .so.
# Thu theo nhịp cố định nên không phụ thuộc tải máy. Thiếu file, quá giờ (RECORD_SECONDS), có lỗi hay phép đo FAIL thì thoát khác 0.
source "$(dirname "$0")/../scripts/lib.sh"
case ${1:-} in
  '') scene=audio_test analyze=analyze_car_audio.py out=$ROOT/.scratch/V01-10 files=({master,engine,tires,wind}.wav state.csv) ;;
  gearbox) scene=gearbox_audio_test analyze=analyze_gearbox_audio.py out=$ROOT/.scratch/V02-07/audio files=({master,engine,gearbox}.wav events.csv) ;;
  *) die "Không hiểu '$1': dùng gearbox hoặc không ghi gì" ;;
esac
mkdir -p "$out"
godot_import
# Xóa kết quả lần trước để thiếu file là thấy ngay.
rm -f "$out"/{*.wav,state.csv,events.csv,spectrogram.png}
# Bản thu dài 20-37 giây theo đồng hồ thật; máy bận thì chờ lâu hơn chứ kết quả không đổi (mix_recorder.gd).
limit=${RECORD_SECONDS:-400}
rc=0
timeout "$limit" "$GODOT" --headless --fixed-fps 60 --path "$ROOT/game" "res://audio/$scene.tscn" -- --out="$out" >"$out/record.log" 2>&1 || rc=$?
[[ $rc -ne 124 ]] || die "Thu bị cắt vì quá $limit giây, xem $out/record.log"
if [[ $rc -ne 0 ]] || grep -q 'ERROR' "$out/record.log"; then
  tail -20 "$out/record.log"; die "Thu hỏng (mã thoát $rc), xem $out/record.log"
fi
missing=()
for f in "${files[@]}"; do [[ -s $out/$f ]] || missing+=("$f"); done
((${#missing[@]} == 0)) || die "Thu xong mà thiếu: ${missing[*]}, xem $out/record.log"
uv run --script "$ROOT/tools/$analyze" "$out" || die "Phân tích bản thu không đạt (các dòng FAIL ở trên), xem $out"
[[ -s $out/spectrogram.png ]] || die "Phân tích xong mà thiếu spectrogram.png"
echo "Bản thu và ảnh phổ: $out"
