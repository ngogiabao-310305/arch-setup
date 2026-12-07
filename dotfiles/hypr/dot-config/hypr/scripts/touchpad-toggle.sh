#!/usr/bin/env bash
set -euo pipefail
label() { python3 "$(dirname -- "$(realpath -- "$0")")/dms_locale.py" "$1"; }
state="${XDG_RUNTIME_DIR:-/tmp}/touchpad-disabled"
dev="$(hyprctl -j devices | jq -r '.mice[] | select(.name | test("touchpad"; "i")) | .name' | head -n1)"
[[ -n "$dev" ]] || { notify-send "$(label "Touchpad not found")"; exit 1; }

if [[ -f "$state" ]]; then
    hyprctl eval "hl.device({ name = \"$dev\", enabled = true })" >/dev/null
    rm -f "$state"; notify-send -a "Touchpad" "$(label "Touchpad enabled")" || true
else
    hyprctl eval "hl.device({ name = \"$dev\", enabled = false })" >/dev/null
    touch "$state"; notify-send -a "Touchpad" "$(label "Touchpad disabled")" || true
fi
