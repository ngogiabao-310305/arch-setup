#!/usr/bin/env bash
# Bật/tắt touchpad (cho phím Fn tắt touchpad)
set -euo pipefail
state="${XDG_RUNTIME_DIR:-/tmp}/touchpad-disabled"
dev="$(hyprctl -j devices | jq -r '.mice[] | select(.name | test("touchpad"; "i")) | .name' | head -n1)"
[[ -n "$dev" ]] || { notify-send "Không tìm thấy touchpad"; exit 1; }

if [[ -f "$state" ]]; then
    hyprctl eval "hl.device({ name = \"$dev\", enabled = true })" >/dev/null
    rm -f "$state"; notify-send -a "Touchpad" "Touchpad đã BẬT" || true
else
    hyprctl eval "hl.device({ name = \"$dev\", enabled = false })" >/dev/null
    touch "$state"; notify-send -a "Touchpad" "Touchpad đã TẮT" || true
fi
