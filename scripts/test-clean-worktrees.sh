#!/usr/bin/env bash
# Thử scripts/clean-worktrees.sh trên một repo git tạm. Không đụng repo thật.
set -euo pipefail

src=$(cd "$(dirname "$0")" && pwd)/clean-worktrees.sh
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@localhost GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@localhost
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

tmp=$(realpath "$(mktemp -d)")
sleeper=
cleanup() {
  if [[ -n $sleeper ]]; then kill "$sleeper" 2>/dev/null || true; fi
  rm -rf -- "${tmp:?}"
}
trap cleanup EXIT

repo=$tmp/repo
SIX=(target build dist game/.godot game/bin game/models)

git init -q -b main "$repo"
mkdir -p "$repo/scripts" "$repo/game"
cp "$src" "$repo/scripts/"
printf '%s\n' .scratch/ .godot/ /target/ /build/ /dist/ /game/bin/ game/models >"$repo/.gitignore"
echo project >"$repo/game/project.godot"
git -C "$repo" add -A
git -C "$repo" commit -qm base

add() { git -C "$repo" worktree add -q "$@"; }
work() { # <tên>: một commit riêng trên nhánh đó
  echo "$1" >"$tmp/wt/$1/$1.txt"
  git -C "$tmp/wt/$1" add -A
  git -C "$tmp/wt/$1" commit -qm "$1"
}
merge() { git -C "$repo" merge -q --no-ff -m "merge $1" "$1"; }

add -b stale "$tmp/wt/stale" # tạo trước khi main đi tiếp, chưa commit gì
for n in merged dirty untracked detached busy kept linked unmerged; do add -b "$n" "$tmp/wt/$n"; work "$n"; done
for n in merged dirty untracked detached busy kept linked; do merge "$n"; done
add -b fresh "$tmp/wt/fresh" # đầu nhánh trùng đầu main

# Thư mục build, báo cáo và thứ ngoài danh sách ở mọi nơi.
fill() { # <thư mục>
  local d
  for d in "${SIX[@]}" .scratch other; do
    [[ $d == game/models && ${1##*/} == linked ]] && continue
    mkdir -p "$1/$d"
    echo data >"$1/$d/file"
  done
}
for d in "$repo" "$tmp"/wt/*; do fill "$d"; done
# other/ không bị ignore thì mọi worktree thành "có file lạ".
echo other/ >>"$repo/.git/info/exclude"
# game/models là symlink ra ngoài worktree.
mkdir -p "$tmp/outside"
echo model >"$tmp/outside/car.glb"
ln -s "$tmp/outside" "$tmp/wt/linked/game/models"

echo change >>"$tmp/wt/dirty/game/project.godot"
echo new >"$tmp/wt/untracked/new.txt"
git -C "$tmp/wt/detached" checkout -q --detach
(cd "$tmp/wt/busy" && exec sleep 300) &
sleeper=$!
for _ in $(seq 100); do
  [[ $(readlink "/proc/$sleeper/cwd") == "$tmp/wt/busy" ]] && break
  sleep 0.05
done

snapshot() { (cd "$tmp" && find . -path '*/.git' -prune -o -print | LC_ALL=C sort); }
run() { (cd "$repo" && bash scripts/clean-worktrees.sh --keep kept "$@"); }
# Những dòng phải biến mất khi dọn các thư mục <đường dẫn tương đối với $tmp>.
without() { # <ảnh chụp> <thư mục>...
  local out=$1 d
  shift
  for d in "$@"; do
    out=$(awk -v d="./$d" '$0 != d && index($0, d "/") != 1' <<<"$out")
  done
  printf '%s\n' "$out"
}

failed=0
check() { # <tên ca> <lệnh>...
  local name=$1
  shift
  if "$@"; then echo "PASS  $name"; else echo "FAIL  $name"; failed=1; fi
}
same() { [[ $1 == "$2" ]] || { diff <(echo "$1") <(echo "$2") || true; return 1; }; }
line() { grep -E "^$2 " <<<"$1" | grep -qF -- "$3"; }

before=$(snapshot)
listing=$(run)
echo "$listing"
check "liệt kê không xóa gì" same "$before" "$(snapshot)"
check "đã gộp: sẽ dọn" line "$listing" merged 'SẼ DỌN'
check "chưa gộp: bỏ qua" line "$listing" unmerged 'chưa gộp vào main'
check "thay đổi chưa commit: bỏ qua" line "$listing" dirty 'chưa commit'
check "file lạ: bỏ qua" line "$listing" untracked 'file lạ'
check "HEAD rời: bỏ qua" line "$listing" detached 'HEAD rời'
check "vừa tạo, trùng đầu main: bỏ qua" line "$listing" fresh 'chưa có commit riêng'
check "tạo từ main cũ, chưa commit: bỏ qua" line "$listing" stale 'chưa có commit riêng'
check "có tiến trình đứng trong: bỏ qua" line "$listing" busy "tiến trình $sleeper "
check "--keep: bỏ qua" line "$listing" kept '--keep'
check "symlink: giữ" line "$listing" linked 'giữ game/models: symlink'
check "checkout chính: bỏ qua" line "$listing" repo 'checkout chính'

gone=()
for d in "${SIX[@]}"; do gone+=("wt/merged/$d"); done
for d in target build dist game/.godot game/bin; do gone+=("wt/linked/$d"); done
applied=$(run --apply)
echo "$applied"
after=$(snapshot)
check "--apply chỉ xóa đúng các đường dẫn của worktree đủ điều kiện" same "$(without "$before" "${gone[@]}")" "$after"
check "--apply in tổng và df" grep -qE '^Đã giải phóng .+ ở 2 worktree' <<<"$applied"
check "file ngoài worktree qua symlink còn nguyên" test -s "$tmp/outside/car.glb"

run --apply --main >/dev/null
check "--main chỉ xóa thêm dist/, build/ của checkout chính" same "$(without "$after" repo/dist repo/build)" "$(snapshot)"
tracked_intact() {
  local d
  for d in "$repo" "$tmp"/wt/*; do
    [[ $d == */dirty ]] && continue
    [[ -z $(git -C "$d" status --porcelain --untracked-files=no) && -s $d/.scratch/file ]] || return 1
  done
}
check ".scratch/ và file git còn nguyên ở mọi nơi" tracked_intact

if ((failed)); then
  echo "test-clean-worktrees: FAIL"
  exit 1
fi
echo "test-clean-worktrees: PASS"
