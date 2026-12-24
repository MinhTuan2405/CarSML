#!/usr/bin/env bash
# Chuẩn bị đồ cho bản Windows: export template và image MinGW + Wine. Có rồi thì bỏ qua.
source "$(dirname "$0")/lib.sh"

if [[ ! -f $GODOT_TEMPLATES/windows_release_x86_64.exe ]]; then
  step "Giải nén export template Windows"
  mkdir -p "$GODOT_TEMPLATES"
  unzip -j -o "$GODOT_TEMPLATES_TPZ" templates/version.txt templates/windows_release_x86_64.exe -d "$GODOT_TEMPLATES"
fi
if ! docker image inspect "$TOOLCHAIN_IMAGE" >/dev/null 2>&1; then
  step "Dựng image $TOOLCHAIN_IMAGE (vài phút, chỉ lần đầu)"
  docker build -t "$TOOLCHAIN_IMAGE" "$ROOT/scripts/docker" >"$LOG_DIR/docker-build.log" 2>&1 \
    || { tail -40 "$LOG_DIR/docker-build.log"; die "Không dựng được image"; }
fi
