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

if [[ -z "${XDG_RUNTIME_DIR:-}" ]]; then
    notify 'The desktop session directory is unavailable.'
    exit 1
fi

# Acquire the lock inside the terminal. A terminal server may detach immediately.
if [[ ${2:-} != --inside ]]; then
    /usr/bin/dms ipc call dash close >/dev/null 2>&1 || true
    wrapper=
    script="$plugin_dir/launch-update.sh"
    # Some terminals pass -e arguments through a shell without quoting them.
    # Use a private, self-removing script only for paths with shell characters.
    if [[ $script == *[!a-zA-Z0-9_./-]* ]]; then
        wrapper=$(mktemp /tmp/arch-update.XXXXXXXXXX)
        printf 'unlink -- %q\nexec /usr/bin/bash %q %q --inside\n' "$wrapper" "$script" "$target" > "$wrapper"
        args=(/usr/bin/bash "$wrapper")
    else
        args=(/usr/bin/bash "$script" "$target" --inside)
    fi
    "$HOME/.local/bin/desktop-launch" terminal "${args[@]}" || {
        if [[ -n ${wrapper:-} ]]; then unlink -- "$wrapper" || true; fi
        notify 'Could not open the update window.'
        exit 1
    }
    exit 0
fi

umask 077
exec 9>>"$XDG_RUNTIME_DIR/dms-$target-system-update.lock"
if ! /usr/bin/flock --nonblock 9; then
    notify 'The update window is already open.'
    exit 0
fi

status=0
"${command[@]}" || status=$?
if [[ -t 0 ]]; then
    read -r -p "Press Enter to close. " _ || true
fi
exit "$status"
