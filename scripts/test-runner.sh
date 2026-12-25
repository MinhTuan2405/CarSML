#!/usr/bin/env bash
# Thử chính bộ chạy test bằng Godot giả, trong bản sao tạm: bài hỏng, treo, có cảnh báo lạ, thiếu dòng trong docs/tests.md đều phải bị báo.
source "$(dirname "$0")/lib.sh"
step "Bộ chạy test báo đúng bài hỏng"
tmp=$(mktemp -d)
trap 'rm -rf "${tmp:?}"' EXIT
mkdir -p "$tmp/scripts/docker" "$tmp/docs" "$tmp/game/models"
cp -r "$ROOT/scripts/lib.sh" "$ROOT/scripts/tests" "$tmp/scripts/"
cp "$ROOT/scripts/docker/Dockerfile" "$tmp/scripts/docker/"
echo x >"$tmp/game/models/player_sedan.glb"
cat >"$tmp/scripts/tests/godot.txt" <<'T'
good     5 0.1 20 - @ -- good
bad      5 0.1 20 - @ -- bad
silent   5 0.1 20 - @ -- silent
warns    5 0.1 20 - @ -- warns
hangs    5 0.1  1 - @ -- hangs
greedy 0.1 0.1 20 - @ -- greedy
second   5 0.1 20 u @ -- second
third    5 0.1 20 u @ -- third
T
cat >"$tmp/godot" <<'G'
#!/usr/bin/env bash
case ${*: -1} in
  good) ;;
  bad) echo '[DRIVE] RESULT FAIL'; exit 1 ;;
  silent) exit 0 ;;
  warns) echo 'WARNING: lạ' ;;
  hangs) sleep 30 ;;
  greedy) timeout 0.4 bash -c 'while :; do :; done' || true ;;
  second) sleep 0.3; echo x >"$XDG_DATA_HOME/file" ;;
  third) [[ -s $XDG_DATA_HOME/file ]] || exit 1 ;;
esac
echo '[DRIVE] RESULT PASS'
G
chmod +x "$tmp/godot"

in_copy() { # <lệnh...> chạy với lib.sh của bản sao
  env -u TIMES -u OWNS_TIMES GODOT="$tmp/godot" bash -c 'source "$1/scripts/lib.sh"; shift; "$@"' _ "$tmp" "$@" 2>&1
}
expect() { # <tên> <mã thoát mong đợi: 0 hay khác> <mẫu phải có> <lệnh...>
  local name=$1 want=$2 pattern=$3 out rc=0; shift 3
  out=$(in_copy "$@") || rc=$?
  if [[ $want == 0 && $rc -ne 0 || $want != 0 && $rc -eq 0 ]] || ! grep -qE "$pattern" <<<"$out"; then
    printf '%s\n' "$out"; die "Bộ chạy test: ca \"$name\" sai (mã $rc, cần thấy: $pattern)"
  fi
  echo "PASS $name"
}
expect "bài đạt" 0 '^PASS good$' run_godot_tests good
expect "bài hỏng, im lặng, cảnh báo, treo" 1 'không đạt: bad silent warns hangs\.' run_godot_tests
expect "treo thì bị cắt" 1 'mã thoát 124' run_godot_tests hangs
expect "bài sau chạy sau bài trước, chung user" 0 '^PASS third$' run_godot_tests third
expect "tên không có" 1 'không có bài nope' run_godot_tests nope
over_budget() { start_times; run_godot_tests greedy good; print_times; }
expect "vượt ngân sách chỉ cảnh báo" 0 'CẢNH BÁO ngân sách: godot greedy' bash -c "$(declare -f over_budget); source $(printf %q "$tmp/scripts/lib.sh"); over_budget"
list=$tmp/list
printf '     Running tests/traffic.rs (target/x/traffic-0123)\na::b: test\nc: test\n' >"$list"
rows() { printf '# Bài\n'; printf '## `godot`\n'; for n in good bad silent warns hangs greedy second; do echo "| \`$n\` | x |"; done; printf '## `traffic`\n| `a::b` | x |\n| `gone` | x |\n'; }
rows >"$tmp/docs/tests.md"
expect "thiếu trong docs/tests.md" 1 'THIẾU.*godot third' python3 "$tmp/scripts/tests/run.py" inventory "$list"
expect "thiếu bài Rust" 1 'THIẾU.*traffic c$' python3 "$tmp/scripts/tests/run.py" inventory "$list"
expect "thừa trong docs/tests.md" 1 'THỪA.*traffic gone' python3 "$tmp/scripts/tests/run.py" inventory "$list"
{ rows | sed 's/`gone`/`c`/; s/^## `traffic`/| `third` | x |\n&/'; } >"$tmp/docs/tests.md"
expect "đủ" 0 'có đủ 10 bài' python3 "$tmp/scripts/tests/run.py" inventory "$list"
