#!/usr/bin/env bash
# Thử đường cập nhật THẬT: dựng bản 0.0.1, mở bằng Wine trong container CÓ mạng, để nó tự cập nhật từ GitHub Release (địa chỉ
# trong data/update.json, HTTPS) lên bản mới nhất, rồi so mọi file với ZIP tải riêng bằng curl. Không dùng token.
# Cần mạng và một bản đã phát hành nên không nằm trong build-all.sh: chạy tay sau mỗi lần phát hành.
# Dùng: scripts/test-update-live.sh [version mong đợi]   (mặc định: version trong Cargo.toml)
source "$(dirname "$0")/lib.sh"
cd "$ROOT"
version=${1:-$(app_version)}
OLD_VERSION=0.0.1
name=CarSML-v$version-win64.zip
work=$ROOT/.scratch/update-live
rm -rf "${work:?}"
mkdir -p "$work/releases/ok" "$work/logs"
# Wine lấy kho chứng chỉ gốc của "Windows" từ file này; image không có gói ca-certificates. Windows thật có sẵn kho của nó.
ca=${CA_BUNDLE-/etc/ssl/certs/ca-certificates.crt}
ca_mount=()
if [[ -n $ca ]]; then
  [[ -f $ca ]] || die "Không có $ca, đặt CA_BUNDLE tới file chứng chỉ gốc"
  ca_mount=(-v "$ca:/etc/ssl/certs/ca-certificates.crt:ro")
fi

step "Tải bản v$version đã phát hành để đối chiếu"
url=$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["release_url"])' data/update.json)
curl -fsS -m 60 -A CarSML "$url" -o "$work/latest.json" || die "Không hỏi được $url"
python3 -I - "$work/latest.json" "$version" "$name" >"$work/urls" <<'PY' || die "Bản mới nhất trên GitHub không phải v$version đầy đủ file"
import json, sys
release = json.load(open(sys.argv[1]))
assets = {a["name"]: a["browser_download_url"] for a in release["assets"]}
if release["tag_name"] != "v" + sys.argv[2] or release["draft"] or release["prerelease"]:
    sys.exit(f"bản mới nhất là {release['tag_name']}")
print(assets[sys.argv[3]], assets["SHA256SUMS"], sep="\n")
PY
{ read -r zip_url; read -r sums_url; } <"$work/urls"
curl -fsSL -m 900 -A CarSML "$zip_url" -o "$work/releases/ok/$name" || die "Không tải được $zip_url"
curl -fsSL -m 60 -A CarSML "$sums_url" -o "$work/releases/ok/SHA256SUMS" || die "Không tải được $sums_url"
(cd "$work/releases/ok" && sha256sum -c SHA256SUMS) || die "ZIP tải về sai checksum"
unzip -q "$work/releases/ok/$name" -d "$work/releases/ok"

step "Dựng bản $OLD_VERSION"
"$ROOT/scripts/setup-windows-target.sh"
build_other_version "$OLD_VERSION" "$work/old-src" "$LOG_DIR/live-old-build.log"
old=$work/old-src/build/windows
# Bỏ file .bat ở bản cũ để thấy bản cập nhật thêm nó vào.
rm -f "${old:?}/CarSML-an-toan.bat"

step "Bản $OLD_VERSION tự cập nhật qua HTTPS"
log=$LOG_DIR/update-live.log
rc=0
docker run --rm -e LIVE=1 -e PLAY_LIMIT=1200 "${ca_mount[@]}" \
  -v "$old:/old:ro" -v "$work/releases:/releases:ro" -v "$work/logs:/logs" \
  -v "$ROOT/scripts/update-cases.sh:/cases.sh:ro" \
  "$TOOLCHAIN_IMAGE" bash /cases.sh "$OLD_VERSION" "$version" update_ok >"$log" 2>&1 || rc=$?
cat "$log"
step "Log của trình bấm và của game"
cat "$work/logs/player-live.log"
grep -E '\[UPDATE|ERROR|WARNING' "$work/logs/game-live.log" | tr -d '\r' || true
# Chạy một ca thì cases.sh không in dòng RESULT tổng.
if [[ $rc -ne 0 ]] || grep -q '^\[UPDATE\] FAIL' "$log"; then die "Cập nhật thật FAIL, log ở $work/logs"; fi
for f in new_version_reopened new_version_is_latest replaced_CarSML.exe replaced_CarSML.pck settings_untouched new_version_smoke_test; do
  grep -qxF "[UPDATE] PASS $f" "$log" || die "Cập nhật thật thiếu bước $f"
done
rm -rf "${work:?}/old-src" "${work:?}/releases"
step "Cập nhật thật lên v$version: PASS"
