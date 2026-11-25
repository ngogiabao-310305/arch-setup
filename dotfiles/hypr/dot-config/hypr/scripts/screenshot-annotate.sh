#!/usr/bin/env bash
# Chụp màn hình rồi mở Satty để vẽ, chú thích, làm mờ thông tin nhạy cảm.
# Trong Satty: Ctrl+C = copy, Ctrl+S = lưu vào ~/Pictures/Screenshots
#   screenshot-annotate.sh        → chọn vùng
#   screenshot-annotate.sh full   → toàn màn hình đang dùng
set -euo pipefail
dir="$HOME/Pictures/Screenshots"; mkdir -p "$dir"
out="$dir/$(date +%Y-%m-%d_%H-%M-%S).png"

if [[ "${1:-}" == "full" ]]; then
    mon="$(hyprctl -j monitors | jq -r '.[] | select(.focused) | .name')"
    grim -o "$mon" - | satty -f - --copy-command wl-copy --output-filename "$out" --early-exit
else
    geom="$(slurp -d)" || exit 0          # bấm Esc để hủy
    grim -g "$geom" - | satty -f - --copy-command wl-copy --output-filename "$out" --early-exit
fi
