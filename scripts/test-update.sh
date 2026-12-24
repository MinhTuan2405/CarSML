#!/usr/bin/env bash
# Thử tự cập nhật từ đầu tới cuối trên bản Windows bằng Wine headless: dựng thêm một bản có version cao hơn, đưa lên máy chủ
# giả ở 127.0.0.1, mở bản hiện tại, bấm Cập nhật, rồi kiểm bản mở lại đúng là bản mới. Kèm các ca lỗi.
# Cần build/windows/ (scripts/build-windows.sh). Dùng lại target/ nên chỉ biên dịch lại hai crate của game.
source "$(dirname "$0")/lib.sh"
[[ -f $WINDOWS_OUT/CarSML.exe ]] || die "Chưa có CarSML.exe, chạy scripts/build-windows.sh trước"
cd "$ROOT"

NEW_VERSION=99.0.0
work=$ROOT/.scratch/update-test
rm -rf "$work"
mkdir -p "$work/src" "$work/releases/ok/CarSML" "$work/logs"

step "Dựng bản $NEW_VERSION từ bản sao mã nguồn"
git ls-files -z --cached --others --exclude-standard -- . ':!tickets' | xargs -0 cp --parents -t "$work/src"
old=$(sed -n 's/^version = "\(.*\)"/\1/p' Cargo.toml | head -1)
sed -i "s/^version = \"$old\"/version = \"$NEW_VERSION\"/" "$work/src/Cargo.toml"
sed -i "s|^config/version=.*|config/version=\"$NEW_VERSION\"|" "$work/src/game/project.godot"
sed -i "/^name = \"carsml-/{n;s/\"$old\"/\"$NEW_VERSION\"/}" "$work/src/Cargo.lock"
CARGO_TARGET_DIR=$ROOT/target WINDOWS_TARGET_DIR=$ROOT/target/windows "$work/src/scripts/build-windows.sh" --allow-missing-models \
  >"$LOG_DIR/update-build.log" 2>&1 || { tail -40 "$LOG_DIR/update-build.log"; die "Không dựng được bản $NEW_VERSION"; }

step "Đóng gói theo quy ước phát hành"
name=CarSML-v$NEW_VERSION-win64.zip
releases=$work/releases
cp -r "$work/src/build/windows/." "$releases/ok/CarSML/"
publish() { # <thư mục>: ghi SHA256SUMS và release.json cho file ZIP trong đó
  (cd "$1" && sha256sum "$name" >SHA256SUMS)
  cat >"$1/release.json" <<JSON
{"tag_name": "v$NEW_VERSION", "draft": false, "prerelease": false, "body": "## Bản thử\n- Kiểm tra tự cập nhật", "assets": [
  {"name": "$name", "size": $(stat -c %s "$1/$name"), "browser_download_url": "BASE/dl/$name"},
  {"name": "SHA256SUMS", "size": $(stat -c %s "$1/SHA256SUMS"), "browser_download_url": "BASE/dl/SHA256SUMS"}]}
JSON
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
  "$TOOLCHAIN_IMAGE" bash /cases.sh "$old" "$NEW_VERSION" >"$LOG_DIR/update-windows.log" 2>&1 || rc=$?
cat "$LOG_DIR/update-windows.log"
[[ $rc -eq 0 ]] && grep -qx '\[UPDATE\] RESULT PASS' "$LOG_DIR/update-windows.log" || die "Test cập nhật FAIL, xem $work/logs"
rm -rf "$work/src" "$work/releases"
