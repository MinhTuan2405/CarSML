#!/usr/bin/env bash
# Chạy cảnh thu thử (headless, không cần loa) rồi phân tích bản thu. Dùng: tools/record_car_audio.sh [gearbox]
#   không ghi gì: máy, lốp, gió, 37 giây; kết quả ở .scratch/V01-10/
#   gearbox     : vào số, rít số, chết máy, đề lại, cần số tự động, 20 giây; kết quả ở .scratch/V02-07/audio/
# Có *.wav, state.csv hoặc events.csv, spectrogram.png. Chạy scripts/test.sh trước để có .so.
source "$(dirname "$0")/../scripts/lib.sh"
case ${1:-} in
  '') scene=audio_test analyze=analyze_car_audio.py out=$ROOT/.scratch/V01-10 ;;
  gearbox) scene=gearbox_audio_test analyze=analyze_gearbox_audio.py out=$ROOT/.scratch/V02-07/audio ;;
  *) die "Không hiểu '$1': dùng gearbox hoặc không ghi gì" ;;
esac
mkdir -p "$out"
godot_import
timeout 90 "$GODOT" --headless --path "$ROOT/game" "res://audio/$scene.tscn" -- --out="$out" >"$out/record.log" 2>&1 \
  || { tail -20 "$out/record.log"; die "Thu hỏng"; }
if grep -E 'ERROR' "$out/record.log"; then die "Bản thu có lỗi, xem $out/record.log"; fi
uv run --script "$ROOT/tools/$analyze" "$out"
