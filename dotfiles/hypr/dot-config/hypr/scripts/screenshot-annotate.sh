#!/usr/bin/env bash
set -euo pipefail
dir="$HOME/Pictures/Screenshots"; mkdir -p "$dir"
out="$dir/$(date +%Y-%m-%d_%H-%M-%S).png"

if [[ "${1:-}" == "full" ]]; then
    mon="$(hyprctl -j monitors | jq -r '.[] | select(.focused) | .name')"
    grim -o "$mon" - | satty -f - --copy-command wl-copy --output-filename "$out" --early-exit
else
    geom="$(slurp -d)" || exit 0
    grim -g "$geom" - | satty -f - --copy-command wl-copy --output-filename "$out" --early-exit
fi
