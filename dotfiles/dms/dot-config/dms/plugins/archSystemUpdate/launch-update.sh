#!/usr/bin/env bash
set -eu

notify() {
    /usr/bin/notify-send --app-name="$title" "$title" "$1"
}

target=${1:-arch}
plugin_dir=$(dirname -- "${BASH_SOURCE[0]}")
case "$target" in
    arch)
        title='Update Arch Linux'
        helper="$plugin_dir/update-arch.sh"
        command=(/usr/bin/bash "$helper")
        [[ -r "$helper" && -x /usr/bin/checkupdates && -x /usr/bin/paru ]] || { notify 'The Arch updater is unavailable.'; exit 1; }
        ;;
    kali)
        title='Update Kali Linux'
        helper="$plugin_dir/update-kali.py"
        command=(/usr/bin/python3 "$helper")
        [[ -r "$helper" && -x /usr/bin/virsh ]] || { notify 'The Kali updater or virsh is unavailable.'; exit 1; }
        ;;
    *) exit 2 ;;
esac

if [[ ! -x /usr/bin/ghostty ]]; then
    notify 'Ghostty is unavailable.'
    exit 1
fi

if [[ -z "${XDG_RUNTIME_DIR:-}" ]]; then
    notify 'The desktop session directory is unavailable.'
    exit 1
fi

umask 077
exec 9>>"$XDG_RUNTIME_DIR/dms-$target-system-update.lock"
if ! /usr/bin/flock --nonblock 9; then
    notify 'The update window is already open.'
    exit 0
fi

/usr/bin/dms ipc call dash close >/dev/null 2>&1 || true
if ! /usr/bin/ghostty --gtk-single-instance=false --wait-after-command=true --title="$title" -e "${command[@]}"; then
    notify 'Could not open the update window.'
    exit 1
fi
