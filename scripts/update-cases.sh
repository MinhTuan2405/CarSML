#!/usr/bin/env bash
# Chạy trong container Wine, do scripts/test-update.sh gọi: các ca cập nhật trên bản Windows. Mỗi ca một Wine prefix và một
# bản cài riêng nên chạy song song được.
set -uo pipefail
OLD=$1 NEW=$2
# Dấu cách, dấu tiếng Việt, ngoặc và & là những thứ hay làm hỏng script .cmd.
PLACE="Trò chơi (x86) & bạn"

# Hàm cài, gỡ cho ca `installed`; nạp trước để pass, fail bên dưới thắng.
[[ ! -f /installer-cases.sh ]] || source /installer-cases.sh
fail() { echo "[UPDATE] FAIL $*"; touch /tmp/failed; }
pass() { echo "[UPDATE] PASS $*"; }
expect() { # <tên> <biểu thức grep> <file>
  if grep -qE -- "$2" "$3"; then pass "$1"; else fail "$1: không thấy '$2'"; sed 's/^/    /' "$3"; fi
}
same() { if cmp -s "$2" "$3"; then pass "$1"; else fail "$1: $2 khác $3"; fi; }

# Dựng Wine prefix và thư mục cài cho một ca, đặt HOME_DIR, GAME, LOG.
setup() { # <ca> [thư mục cha]
  export WINEPREFIX=/tmp/prefix-$1
  cp -r /opt/wineprefix "$WINEPREFIX"
  GAME="${2:-/games-$1}/$PLACE/CarSML"
  mkdir -p "$GAME" && cp -r /old/. "$GAME/"
  USER_DIR=$(echo "$WINEPREFIX"/drive_c/users/*/AppData/Roaming | head -1)/CarSML
  mkdir -p "$USER_DIR"
  LOG=$USER_DIR/update-test.log
}
serve() { # <thư mục phát hành> <cổng>
  (cd / && exec wine "$GAME/../server/CarSML.exe" --headless -- --fake-releases "Z:/releases/$1" "$2") >"/logs/server-$1-$2.log" 2>&1 &
  for _ in $(seq 60); do grep -q SERVER "/logs/server-$1-$2.log" 2>/dev/null && return; sleep 0.5; done
  fail "máy chủ giả $1 không mở được"
}
server_copy() { mkdir -p "$GAME/../server" && cp -r /old/. "$GAME/../server/"; }
play() { # <cổng | live>: mở game từ thư mục khác, chờ dòng RESULT kể cả của bản được mở lại
  (cd / && timeout "${PLAY_LIMIT:-170}" wine "$GAME/CarSML.exe" --headless -- --update-test "$([[ $1 == live ]] && echo live || echo "http://127.0.0.1:$1")") >"/logs/game-$1.log" 2>&1
  for _ in $(seq "${PLAY_LIMIT:-90}"); do sleep 0.5; grep -q RESULT "$LOG" 2>/dev/null && break; sleep 0.5; done
  cp "$LOG" "/logs/player-$1.log" 2>/dev/null || echo "không có log" >"/logs/player-$1.log"
}

update_ok() {
  setup ok
  echo '{"version": 1, "values": {"graphics": "low", "volume_car": 0.25}}' >"$USER_DIR/settings.json"
  echo "của người chơi" >"$GAME/ghi chú.txt"
  # Chuyến đang lưu, đã đi 390 m. Chỉ test-update.sh đưa file này vào, vì bản phát hành cũ chưa biết lưu chuyến.
  if [[ -f /trip.json ]]; then mkdir -p "$USER_DIR/saves" && cp /trip.json "$USER_DIR/saves/trip.json"; fi
  local settings_before; settings_before=$(cat "$USER_DIR/settings.json")
  # LIVE: hỏi và tải từ nguồn thật trong data/update.json; /releases/ok chỉ còn để so file.
  if [[ -n ${LIVE:-} ]]; then play live; else server_copy; serve ok 8101; play 8101; fi
  expect old_version_runs "^mở game version=$OLD core=$OLD " "$LOG"
  expect offer_seen "^thấy 'Có bản mới v$NEW', bấm 'Cập nhật'" "$LOG"
  expect new_version_reopened "^mở game version=$NEW core=$NEW last_run=updated graphics=low" "$LOG"
  if [[ -f /trip.json ]]; then
    expect trip_seen_by_old_version "^bản $OLD thấy chuyến đang lưu 390 m" "$LOG"
    expect trip_seen_by_new_version "^bản $NEW thấy chuyến đang lưu 390 m" "$LOG"
    same trip_untouched "$USER_DIR/saves/trip.json" /trip.json
  fi
  expect new_version_is_latest "^RESULT đang dùng bản mới nhất" "$LOG"
  local file
  # Mọi file của bản mới, kể cả file bản cũ chưa có, phải nằm đúng chỗ.
  while read -r file; do
    same "replaced_$file" "$GAME/$file" "/releases/ok/CarSML/$file"
  done < <(cd /releases/ok/CarSML && find . -type f | sed 's|^\./||' | sort)
  [[ $(cat "$USER_DIR/settings.json") == "$settings_before" ]] && pass settings_untouched || fail settings_untouched
  [[ -f $GAME/ghi\ chú.txt ]] && pass player_files_untouched || fail player_files_untouched
  sleep 2
  [[ ! -e $GAME/update-tmp ]] && pass staging_removed || { fail "staging_removed"; ls -R "$GAME/update-tmp"; }
  (cd / && timeout 90 wine "$GAME/CarSML.exe" --headless --smoke-test) >/logs/smoke-new.log 2>&1
  expect new_version_smoke_test "RESULT PASS" /logs/smoke-new.log
}

# Cài bằng bộ cài, tự cập nhật, rồi gỡ: chỉ còn file của người chơi. Bản cũ có cu.txt mà bản mới đã bỏ.
installed() {
  open_prefix installed
  mkdir -p "$USER_DIR" "$GAME"
  LOG=$USER_DIR/update-test.log
  echo "của người chơi" >"$GAME/ghi chú.txt"
  run_setup /old-setup.exe "$GAME"
  is setup_installs_old_version "$RC $(value DisplayVersion)" "0 $OLD"
  # Máy chủ giả chạy mãi nên cần Wine prefix riêng: bộ gỡ chờ mọi tiến trình trong prefix của game kết thúc.
  local mine=$WINEPREFIX
  export WINEPREFIX=/tmp/prefix-server; cp -r /opt/wineprefix "$WINEPREFIX"
  server_copy; serve ok 8106
  export WINEPREFIX=$mine
  play 8106
  expect installed_copy_updates "^mở game version=$NEW core=$NEW last_run=updated" "$LOG"
  same installed_copy_has_new_files "$GAME/CarSML.pck" /releases/ok/CarSML/CarSML.pck
  is apps_shows_new_version "$(value DisplayVersion)" "$NEW"
  rm -rf "${GAME:?}/../server"
  # `play` trả về ngay khi thấy dòng RESULT, lúc bản mới mở lại còn đang thoát. Bộ gỡ chạy lặng gặp exe còn bị giữ thì thoát mã 4 và không gỡ gì.
  if wait_prefix; then pass installed_copy_exits; else fail "installed_copy_exits: còn $(pgrep -af 'CarSML|cmd\.exe' | paste -sd' ')"; fi
  uninstall_checked "$GAME"
  is uninstall_after_update_exit_code "$RC" 0
  is uninstall_after_update_leaves_player_files_only "$(cd "$GAME" && find . -mindepth 1 | paste -sd' ')" "./ghi chú.txt"
  no_key uninstall_after_update_removes_registry_entry
}

refused() { # <ca> <cổng> <mã lỗi>
  setup "$1"; server_copy
  serve "$1" "$2"
  play "$2"
  expect "$1_reported" "^RESULT lỗi $3: " "$LOG"
  same "$1_keeps_old_version" "$GAME/CarSML.exe" /old/CarSML.exe
  [[ ! -e $GAME/update-tmp && -z $(find "/games-$1" "$WINEPREFIX" -name thoat.txt) ]] && pass "$1_leaves_nothing" || fail "$1_leaves_nothing"
}

disk_full() {
  setup full /small
  mkdir -p /srv-full/server && cp -r /old/. /srv-full/server/
  (cd / && exec wine /srv-full/server/CarSML.exe --headless -- --fake-releases Z:/releases/ok 8104) >/logs/server-full.log 2>&1 &
  for _ in $(seq 60); do grep -q SERVER /logs/server-full.log && break; sleep 0.5; done
  play 8104
  expect disk_full_reported "^RESULT lỗi disk_full: " "$LOG"
  same disk_full_keeps_old_version "$GAME/CarSML.exe" /old/CarSML.exe
}

silent() {
  setup json; server_copy
  serve json 8105
  play 8105
  expect bad_json_is_silent "^RESULT không kiểm tra được, vào menu bình thường, nút lái bấm được" "$LOG"
  rm -f "$LOG"
  # Không có máy chủ nào ở cổng này, như khi mất mạng.
  play 8199
  expect offline_is_silent "^RESULT không kiểm tra được, vào menu bình thường, nút lái bấm được" "$LOG"
}

# Chạy riêng script thay file với một gói thiếu file: phải trả lại đúng bản cũ.
rollback() {
  export WINEPREFIX=/tmp/prefix-rollback
  cp -r /opt/wineprefix "$WINEPREFIX"
  local dir="/games-rollback/$PLACE/CarSML"
  mkdir -p "$dir/update-tmp/new/data" "$dir/data"
  cd "$dir"
  for f in CarSML.pck carsml_godot.dll data/a.txt; do echo "cũ $f" >"$f"; echo "mới $f" >"update-tmp/new/$f"; done
  echo "mới" >update-tmp/new/them.txt
  # Exe là lệnh có thật để bước mở lại chạy được.
  cp "$(find /usr/lib -name hostname.exe -path '*x86_64-windows*' | head -1)" CarSML.exe
  printf 'CarSML.pck\r\ncarsml_godot.dll\r\ndata\r\nthem.txt\r\nkhong-co.bin\r\nCarSML.exe\r\n' >update-tmp/files.txt
  touch update-tmp/running.lock
  sed 's/$/\r/' /apply.cmd >update-tmp/apply.cmd
  (cd update-tmp && timeout 100 wine cmd.exe /d /c '.\apply.cmd') >/logs/rollback.log 2>&1
  expect rollback_state "^rolled_back" update-tmp/state.txt
  local ok=1
  for f in CarSML.pck carsml_godot.dll data/a.txt; do [[ $(cat "$f" 2>/dev/null) == "cũ $f" ]] || ok=0; done
  [[ $ok -eq 1 && ! -e them.txt && -f CarSML.exe ]] && pass rollback_restores_old_files || { fail rollback_restores_old_files; ls -R .; }
}

# Mỗi đợt ba ca cho nhẹ máy. Máy chủ giả không tự thoát, chúng tắt theo container.
run() { local pids=(); for case in "$@"; do $case & pids+=($!); done; wait "${pids[@]}"; }
# Tham số thứ ba: chỉ chạy các ca này, để thử nhanh khi sửa và cho gói thật.
if [[ -n ${3:-} ]]; then
  run $3
else
  run update_ok "refused checksum 8102 checksum" rollback
  run "refused escape 8103 unsafe_archive" disk_full silent installed
fi
if [[ -e /tmp/failed ]]; then echo "[UPDATE] RESULT FAIL"; exit 1; fi
echo "[UPDATE] RESULT PASS"
