#!/usr/bin/env bash
# Liệt kê, rồi với --apply thì xóa, các thư mục dựng lại được ở những worktree có nhánh đã gộp.
#   scripts/clean-worktrees.sh [--apply] [--main] [--into <nhánh>] [--keep <tên>]...
# Mặc định chỉ liệt kê. --main dọn thêm dist/ và build/ của checkout chính.
set -euo pipefail

die() { printf 'LỖI: %s\n' "$*" >&2; exit 1; }

apply=0 clean_main=0 into=main keep=()
while (($#)); do
  case $1 in
    --apply) apply=1 ;;
    --main) clean_main=1 ;;
    --into) into=${2:?--into cần tên nhánh}; shift ;;
    --keep) keep+=("${2:?--keep cần tên worktree}"); shift ;;
    *) die "Tham số lạ: $1" ;;
  esac
  shift
done

repo=$(cd "$(dirname "$0")" && pwd)
into_head=$(git -C "$repo" rev-parse --verify --quiet "refs/heads/$into^{commit}") || die "Không có nhánh $into"
# Đầu của một worktree mới tạo luôn nằm trên chuỗi first-parent của nhánh đích, kể cả khi nhánh đích đã đi tiếp.
# Nhánh đã gộp bằng merge commit thì nằm ngoài chuỗi này.
first_parents=$(git -C "$repo" rev-list --first-parent "$into_head")

# Tiến trình nào đang đứng trong <thư mục>. <bỏ qua> là danh sách pid dạng " 1 2 ".
busy_pid() { # <thư mục> <bỏ qua>; đặt biến BUSY
  local procs proc cwd pid
  # find chạy ở / để chính nó không bị tính; không đọc được cwd của người khác thì bỏ qua.
  procs=$(cd / && find /proc -mindepth 2 -maxdepth 2 -name cwd -printf '%h\t%l\n' 2>/dev/null) || true
  BUSY=
  while IFS=$'\t' read -r proc cwd; do
    pid=${proc#/proc/}
    [[ $pid =~ ^[0-9]+$ && $2 != *" $pid "* ]] || continue
    if [[ $cwd == "$1" || $cwd == "$1"/* || $cwd == "$1 (deleted)" ]]; then BUSY=$pid; return; fi
  done <<<"$procs"
}

# Chính script này và các tiến trình cha của nó.
ancestors() {
  local pid=$$ out=' '
  while ((pid > 1)); do
    out+="$pid "
    pid=$(sed -n 's/^PPid:[[:space:]]*//p' "/proc/$pid/status")
  done
  printf '%s' "$out"
}

human() { numfmt --to=iec --suffix=B "$1"; }

# Một worktree: xét điều kiện, in một dòng, và xóa nếu có --apply.
total=0 count=0 is_main=1
handle() { # <đường dẫn> <đầu nhánh> <nhánh hoặc rỗng>
  local path=$1 head=$2 branch=$3 name=${1##*/} reason='' wt='' changes rel size=0 skip_pids=' ' k
  local rels=(target build dist game/.godot game/bin game/models) targets=() notes=()
  local main=$is_main
  is_main=0
  if ((main)); then
    rels=(build dist)
    # Người gọi thường đứng ngay trong checkout chính.
    skip_pids=$(ancestors)
  fi

  if ((main && !clean_main)); then
    reason='checkout chính (dọn dist/, build/ bằng --main)'
  elif ! wt=$(realpath -e -- "$path" 2>/dev/null) || [[ $wt == / ]]; then
    reason='không còn thư mục'
  elif ((!main)) && [[ -z $branch ]]; then
    reason='HEAD rời'
  elif ((!main)) && ! git -C "$repo" merge-base --is-ancestor "$head" "$into_head"; then
    reason="chưa gộp vào $into"
  elif ((!main)) && grep -qx "$head" <<<"$first_parents"; then
    reason="chưa có commit riêng nào được gộp vào $into (mới tạo?)"
  elif ! changes=$(git --no-optional-locks -C "$wt" status --porcelain --untracked-files=normal); then
    reason='không đọc được git status'
  elif [[ -n $changes ]]; then
    reason='có thay đổi chưa commit hoặc file lạ'
  else
    for k in ${keep[@]+"${keep[@]}"}; do
      if [[ $k == "$name" ]]; then reason='--keep'; fi
    done
    if [[ -z $reason ]]; then
      busy_pid "$wt" "$skip_pids"
      if [[ -n $BUSY ]]; then reason="tiến trình $BUSY đang chạy trong đó"; fi
    fi
  fi

  if [[ -n $reason ]]; then
    printf '%-14s %-14s %-7s %9s  %s\n' "$name" "${branch:--}" 'BỎ QUA' - "$reason"
    return
  fi

  for rel in "${rels[@]}"; do
    local p=$wt/$rel parent
    [[ -e $p || -L $p ]] || continue
    parent=$(realpath -e -- "${p%/*}")
    if [[ -L $p || ($parent != "$wt" && $parent != "$wt"/*) ]]; then
      notes+=("giữ $rel: symlink")
    elif [[ -n $(git -C "$wt" ls-files -- "$rel") ]]; then
      notes+=("giữ $rel: có file trong git")
    else
      targets+=("${wt:?}/${rel:?}")
    fi
  done
  if ((${#targets[@]})); then
    size=$(du -scB1 -- "${targets[@]}" | tail -1 | cut -f1)
    if ((apply)); then rm -rf --one-file-system -- "${targets[@]}"; fi
  fi
  total=$((total + size))
  count=$((count + 1))
  local status='SẼ DỌN' note=''
  if ((apply)); then status='ĐÃ DỌN'; fi
  if ((${#notes[@]})); then note=$(printf '%s; ' "${notes[@]}"); fi
  printf '%-14s %-14s %-7s %9s  %s\n' "$name" "${branch:--}" "$status" "$(human "$size")" "${note%; }"
}

list=$(git -C "$repo" worktree list --porcelain)
main_path='' path='' head='' branch=''
while IFS= read -r line; do
  case $line in
    'worktree '*) path=${line#worktree }; main_path=${main_path:-$path} ;;
    'HEAD '*) head=${line#HEAD } ;;
    'branch '*) branch=${line#branch refs/heads/} ;;
    '') if [[ -n $path ]]; then handle "$path" "$head" "$branch"; fi; path='' head='' branch='' ;;
  esac
done <<<"$list"$'\n'

if ((apply)); then
  printf '\nĐã giải phóng %s ở %d worktree.\n' "$(human "$total")" "$count"
  df -h -- "$main_path"
else
  printf '\nSẽ giải phóng %s ở %d worktree. Chưa xóa gì; thêm --apply để xóa.\n' "$(human "$total")" "$count"
fi
