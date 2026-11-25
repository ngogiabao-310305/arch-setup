#!/usr/bin/env bash
# Bật/tắt webcam bằng cách gỡ/nạp driver uvcvideo.
# (Quyền chạy modprobe không cần mật khẩu được cấp trong /etc/sudoers.d/20-camera)
# Laptop có nắp trượt / công tắc phần cứng thì dùng cái đó là an toàn nhất.
set -euo pipefail
notify() { notify-send -a "Camera" "$@" || true; }

if lsmod | grep -q '^uvcvideo'; then
    if sudo -n /usr/bin/modprobe -r uvcvideo 2>/dev/null; then
        notify -i camera-off "Camera đã TẮT"
    else
        notify -i dialog-error "Không tắt được camera" "Có app nào đang dùng camera không?"
    fi
else
    sudo -n /usr/bin/modprobe uvcvideo && notify -i camera-on "Camera đã BẬT"
fi
