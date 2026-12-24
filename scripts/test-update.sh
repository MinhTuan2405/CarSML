#!/usr/bin/env bash
# Thử tự cập nhật từ đầu tới cuối trên bản Windows bằng Wine headless: dựng thêm một bản có version cao hơn, đưa lên máy chủ
# giả ở 127.0.0.1, mở bản hiện tại, bấm Cập nhật, rồi kiểm bản mở lại đúng là bản mới. Kèm các ca lỗi.
# Cần build/windows/ (scripts/build-windows.sh). Dùng lại target/ nên chỉ biên dịch lại hai crate của game.
source "$(dirname "$0")/lib.sh"
[[ -f $WINDOWS_OUT/CarSML.exe ]] || die "Chưa có CarSML.exe, chạy scripts/build-windows.sh trước"
cd "$ROOT"

NEW_VERSION=99.0.0
work=$ROOT/.scratch/update-test
rm -rf "${work:?}"
mkdir -p "$work/releases/ok/CarSML" "$work/logs"

step "Dựng bản $NEW_VERSION từ bản sao mã nguồn"
old=$(app_version)
build_other_version "$NEW_VERSION" "$work/src" "$LOG_DIR/update-build.log"

step "Đóng gói theo quy ước phát hành"
name=CarSML-v$NEW_VERSION-win64.zip
releases=$work/releases
cp -r "$work/src/build/windows/." "$releases/ok/CarSML/"
publish() { # <thư mục>: ghi SHA256SUMS và release.json cho file ZIP trong đó
  (cd "$1" && sha256sum "$name" >SHA256SUMS)
  write_release "$1" "$NEW_VERSION"
}
(cd "$releases/ok" && zip -q -1 -r "$name" CarSML)
publish "$releases/ok"
# Bản có checksum sai: đổi một chữ số của mã đúng.
mkdir "$releases/checksum" && cp "$releases/ok"/{"$name",SHA256SUMS,release.json} "$releases/checksum/"
sed -i 'y/0123456789abcdef/123456789abcdef0/' "$releases/checksum/SHA256SUMS"
sed -i "s/  .*/  $name/" "$releases/checksum/SHA256SUMS"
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

step "Chạy các ca bằng Wine"
# /small chỉ đủ chỗ cho game hiện tại, không đủ để tải thêm một bản.
small=$(($(du -sm "$WINDOWS_OUT" | cut -f1) + 40))
rc=0
docker run --rm --network none --tmpfs "/small:size=${small}m" \
  -v "$WINDOWS_OUT:/old:ro" -v "$releases:/releases:ro" -v "$work/logs:/logs" \
  -v "$ROOT/scripts/update-cases.sh:/cases.sh:ro" -v "$ROOT/crates/core/src/update/apply.cmd:/apply.cmd:ro" \
  -v "$ROOT/crates/core/tests/data/trip_v1.json:/trip.json:ro" \
  "$TOOLCHAIN_IMAGE" bash /cases.sh "$old" "$NEW_VERSION" >"$LOG_DIR/update-windows.log" 2>&1 || rc=$?
cat "$LOG_DIR/update-windows.log"
[[ $rc -eq 0 ]] && grep -qx '\[UPDATE\] RESULT PASS' "$LOG_DIR/update-windows.log" || die "Test cập nhật FAIL, xem $work/logs"
rm -rf "${work:?}/src" "${work:?}/releases"
