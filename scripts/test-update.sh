#!/usr/bin/env bash
# Thử tự cập nhật từ đầu tới cuối trên bản Windows bằng Wine headless: dựng thêm một bản có version cao hơn, đưa lên máy chủ
# giả ở 127.0.0.1, mở bản hiện tại, bấm Cập nhật, rồi kiểm bản mở lại đúng là bản mới. Kèm các ca lỗi.
# Cần build/windows/ (scripts/build-windows.sh). Dùng lại target/ nên chỉ biên dịch lại hai crate của game.
# --released <file ZIP>...: thay các ca trên bằng việc cho từng bản đã phát hành (ZIP tải từ GitHub) tự cập nhật lên bản mới. Chạy tay khi đổi
# khuôn của SHA256SUMS, của ZIP hay danh sách file phát hành.
source "$(dirname "$0")/lib.sh"
source "$ROOT/scripts/package/stage.sh"
released=()
if [[ ${1:-} == --released ]]; then shift; for f in "$@"; do released+=("$(realpath "$f")"); done; fi
[[ -f $WINDOWS_OUT/CarSML.exe ]] || die "Chưa có CarSML.exe, chạy scripts/build-windows.sh trước"
cd "$ROOT"

NEW_VERSION=99.0.0
work=$ROOT/.scratch/update-test
rm -rf "${work:?}"
mkdir -p "$work/releases/ok" "$work/logs"

step "Dựng bản $NEW_VERSION từ bản sao mã nguồn"
old=$(app_version)
build_other_version "$NEW_VERSION" "$work/src" "$LOG_DIR/update-build.log"

step "Đóng gói theo quy ước phát hành"
name=CarSML-v$NEW_VERSION-win64.zip
releases=$work/releases
stage_package "$work/src/build/windows" "$NEW_VERSION" "$releases/ok/CarSML"
publish() { # <thư mục>: ghi SHA256SUMS và release.json cho file ZIP trong đó, có thêm dòng của bộ cài như bản phát hành thật
  local setup=CarSML-v$NEW_VERSION-Setup.exe
  echo "bộ cài, bộ tự cập nhật không tải" >"$1/$setup"
  (cd "$1" && sha256sum "$setup" "$name" >SHA256SUMS)
  write_release "$1" "$NEW_VERSION"
}
(cd "$releases/ok" && zip -q -1 -r "$name" CarSML)
publish "$releases/ok"
# Bản có checksum sai: xoay mã của ZIP một chữ số.
mkdir "$releases/checksum" && cp "$releases/ok"/{"$name",SHA256SUMS,release.json} "$releases/checksum/"
sed -i -E "/ $name\$/ s/^([0-9a-f]{63})([0-9a-f])/\2\1/" "$releases/checksum/SHA256SUMS"
# Bản có đường dẫn thoát ra ngoài: gói nhỏ, vì phải bị từ chối trước khi giải nén.
mkdir "$releases/escape"
python3 - "$releases/escape/$name" <<'PY'
import sys, zipfile
with zipfile.ZipFile(sys.argv[1], "w") as z:
    for file in ("CarSML.exe", "CarSML.pck", "carsml_godot.dll"):
        z.writestr("CarSML/" + file, "x")
    z.writestr("CarSML/../../thoat.txt", "x")
PY
publish "$releases/escape"
# JSON hỏng.
mkdir "$releases/json" && echo '{"tag_name": ' >"$releases/json/release.json"

update_released() { # <file ZIP>: chạy trong container riêng, kết quả ở $LOG_DIR/update-from-<version>.log
  local v
  v=$(basename "$1" -win64.zip); v=${v#CarSML-v}
  local log=$LOG_DIR/update-from-$v.log
  mkdir -p "$work/old-$v" "$work/logs/$v"
  unzip -q "$1" -d "$work/old-$v"
  docker run --rm --network none -v "$work/old-$v/CarSML:/old:ro" -v "$releases:/releases:ro" -v "$work/logs/$v:/logs" \
    -v "$ROOT/scripts/update-cases.sh:/cases.sh:ro" "$TOOLCHAIN_IMAGE" bash /cases.sh "$v" "$NEW_VERSION" update_ok >"$log" 2>&1 || true
  rm -rf "${work:?}/old-$v"
  grep -qx '\[UPDATE\] PASS new_version_smoke_test' "$log" && grep -qx '\[UPDATE\] RESULT PASS' "$log" || { cat "$log"; return 1; }
  echo "Bản $v: PASS, $(grep -c '^\[UPDATE\] PASS' "$log") phép kiểm"
}
if ((${#released[@]})); then
  step "Các bản đã phát hành tự cập nhật lên $NEW_VERSION"
  jobs=() bad=0
  for zip in "${released[@]}"; do update_released "$zip" & jobs+=($!); done
  for job in "${jobs[@]}"; do wait "$job" || bad=1; done
  [[ $bad -eq 0 ]] || die "Có bản đã phát hành không cập nhật được, xem $LOG_DIR/update-from-*.log"
  rm -rf "${work:?}"/{src,releases}
  exit 0
fi

step "Bộ cài của bản $old, để thử cài rồi tự cập nhật rồi gỡ"
stage_package "$WINDOWS_OUT" "$old" "$work/installed/CarSML"
echo "bản mới không còn file này" >"$work/installed/CarSML/cu.txt"
write_file_list "$work/installed/CarSML"
make_setup "$work/installed/CarSML" "$old" "$work/old-setup.exe"

step "Chạy các ca bằng Wine"
# /small chỉ đủ chỗ cho game hiện tại, không đủ để tải thêm một bản.
small=$(($(du -sm "$WINDOWS_OUT" | cut -f1) + 40))
rc=0
docker run --rm --network none --tmpfs "/small:size=${small}m" \
  -v "$WINDOWS_OUT:/old:ro" -v "$releases:/releases:ro" -v "$work/logs:/logs" \
  -v "$ROOT/scripts/update-cases.sh:/cases.sh:ro" -v "$ROOT/crates/core/src/update/apply.cmd:/apply.cmd:ro" \
  -v "$ROOT/crates/core/tests/data/trip_v1.json:/trip.json:ro" \
  -v "$work/old-setup.exe:/old-setup.exe:ro" -v "$ROOT/scripts/installer-cases.sh:/installer-cases.sh:ro" \
  "$TOOLCHAIN_IMAGE" bash /cases.sh "$old" "$NEW_VERSION" >"$LOG_DIR/update-windows.log" 2>&1 || rc=$?
cat "$LOG_DIR/update-windows.log"
[[ $rc -eq 0 ]] && grep -qx '\[UPDATE\] RESULT PASS' "$LOG_DIR/update-windows.log" || die "Test cập nhật FAIL, xem $work/logs"
rm -rf "${work:?}"/{src,releases,installed,old-setup.exe}
