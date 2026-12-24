#!/usr/bin/env bash
# Kiểm tra công cụ cần để build và test. Báo hết các thứ còn thiếu rồi mới thoát.
source "$(dirname "$0")/lib.sh"

missing=0
ok() { printf '  có     %s\n' "$*"; }
bad() { printf '  THIẾU  %s\n' "$*"; missing=1; }
have() { if command -v "$1" >/dev/null; then ok "$1"; else bad "$1: $2"; fi; }

step "Kiểm tra môi trường"
have cc "cần gcc để link bản Linux"
have unzip "cần để giải nén export template"
have zip "cần để đóng gói bản thử cập nhật"
have uv "cần để kiểm tấm ảnh biển báo (tools/signs/draw_atlas.py), cài: https://docs.astral.sh/uv"
if command -v rustup >/dev/null; then
  # Chạy trong repo để rustup tự cài đúng bản ghim ở rust-toolchain.toml.
  if v=$(cd "$ROOT" && rustc --version); then ok "$v"; else bad "toolchain Rust ghim trong rust-toolchain.toml"; fi
else
  bad "rustup: cài từ https://rustup.rs hoặc đặt CARGO_HOME"
fi
if [[ -x $GODOT ]]; then
  v=$("$GODOT" --headless --version | tail -1)
  if [[ $v == "$GODOT_BUILD" ]]; then ok "Godot $v"; else bad "Godot $GODOT_BUILD (đang là $v)"; fi
else
  bad "Godot $GODOT_BUILD: đặt GODOT=<đường dẫn> (đang tìm ở $GODOT)"
fi
if [[ -f $GODOT_TEMPLATES/windows_release_x86_64.exe || -f $GODOT_TEMPLATES_TPZ ]]; then
  ok "export template 4.8"
else
  bad "export template: đặt GODOT_TEMPLATES_TPZ=<file .tpz> (đang tìm ở $GODOT_TEMPLATES_TPZ)"
fi
if docker info >/dev/null 2>&1; then ok "docker"; else bad "docker đang chạy: cần cho MinGW và Wine"; fi

[[ $missing -eq 0 ]] || die "Môi trường chưa đủ"
