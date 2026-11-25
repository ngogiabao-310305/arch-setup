#!/usr/bin/env bash
# Quay màn hình bằng GPU Screen Recorder (dùng GPU, gần như không tốn CPU)
#   record.sh toggle  → bắt đầu / dừng quay màn hình đang dùng (có tiếng hệ thống)
#   record.sh replay  → bật / tắt chế độ replay (luôn giữ 60 giây gần nhất trong RAM)
#   record.sh save    → lưu 60 giây vừa qua thành file (khi replay đang bật)
set -euo pipefail
vid="$HOME/Videos"; mkdir -p "$vid/Recordings" "$vid/Replays"
mon="$(hyprctl -j monitors | jq -r '.[] | select(.focused) | .name')"
notify() { notify-send -a "Quay màn hình" -i media-record "$@" || true; }

case "${1:-toggle}" in
  toggle)
    if pgrep -f "gpu-screen-recorder.*Recordings" >/dev/null; then
        pkill -INT -f "gpu-screen-recorder.*Recordings"
        notify "Đã dừng quay" "Video lưu trong ~/Videos/Recordings"
    else
        file="$vid/Recordings/$(date +%Y-%m-%d_%H-%M-%S).mp4"
        notify "Bắt đầu quay" "Bấm lại Super+Alt+R để dừng"
        setsid gpu-screen-recorder -w "$mon" -f 60 -a default_output -o "$file" >/dev/null 2>&1 &
    fi ;;
  replay)
    if pgrep -f "gpu-screen-recorder.*Replays" >/dev/null; then
        pkill -INT -f "gpu-screen-recorder.*Replays"
        notify "Đã tắt replay"
    else
        setsid gpu-screen-recorder -w "$mon" -f 60 -a default_output -c mp4 -r 60 -o "$vid/Replays" >/dev/null 2>&1 &
        notify "Đã bật replay" "Super+Alt+S để lưu 60 giây vừa qua"
    fi ;;
  save)
    if pkill -USR1 -f "gpu-screen-recorder.*Replays"; then
        notify "Đã lưu replay" "$vid/Replays"
    else
        notify "Replay chưa bật" "Bấm Super+Alt+P để bật trước"
    fi ;;
  *) echo "Dùng: record.sh toggle|replay|save"; exit 1 ;;
esac
