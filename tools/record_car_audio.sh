#!/usr/bin/env bash
# Chạy cảnh thu thử (37 giây, headless, không cần loa) rồi phân tích bản thu.
# Kết quả: .scratch/V01-10/*.wav, state.csv, spectrogram.png. Chạy scripts/test.sh trước để có .so.
source "$(dirname "$0")/../scripts/lib.sh"
out=$ROOT/.scratch/V01-10
mkdir -p "$out"
godot_import
timeout 90 "$GODOT" --headless --path "$ROOT/game" res://audio/audio_test.tscn -- --out="$out" >"$out/record.log" 2>&1 \
  || { tail -20 "$out/record.log"; die "Thu hỏng"; }
if grep -E 'ERROR' "$out/record.log"; then die "Bản thu có lỗi, xem $out/record.log"; fi
uv run --script "$ROOT/tools/analyze_car_audio.py" "$out"
