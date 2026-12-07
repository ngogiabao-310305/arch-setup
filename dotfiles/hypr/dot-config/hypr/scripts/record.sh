#!/usr/bin/env bash
set -euo pipefail
capture_script="$(dirname -- "$(realpath -- "$0")")/capture-menu.py"
case "${1:-toggle}" in
    toggle) exec python3 "$capture_script" --toggle-recording ;;
    replay) exec python3 "$capture_script" --toggle-replay ;;
    save) exec python3 "$capture_script" --save-replay ;;
    *) printf 'Usage: %s toggle|replay|save\n' "$0" >&2; exit 2 ;;
esac
