#!/usr/bin/env bash
set -euo pipefail
label() { python3 "$(dirname -- "$(realpath -- "$0")")/dms_locale.py" "$1"; }
notify() { notify-send -a "Camera" "$@" || true; }

if grep -q '^uvcvideo ' /proc/modules; then
    if sudo -n /usr/bin/modprobe -r uvcvideo 2>/dev/null; then
        notify -i camera-off "$(label "Camera disabled")"
    else
        notify -i dialog-error "$(label "Could not disable the camera")" "$(label "Check whether an app is using the camera.")"
    fi
else
    sudo -n /usr/bin/modprobe uvcvideo && notify -i camera-on "$(label "Camera enabled")"
fi
