#!/usr/bin/env bash
set -u

cancel_before_install() {
    printf '\nArch update canceled.\n'
    exit 0
}

trap cancel_before_install INT
printf 'Checking Arch and AUR packages...\n'
official_updates=$(/usr/bin/checkupdates)
official_status=$?
if (( official_status != 0 && official_status != 2 )); then
    printf 'Could not check the Arch repositories. Review the output above.\n' >&2
    exit 1
fi

aur_updates=$(/usr/bin/paru -Qua 2>&1)
aur_status=$?
if (( aur_status != 0 )) && [[ "$aur_status" != 1 || -n "$aur_updates" ]]; then
    printf 'Could not check the AUR.\n%s\n' "$aur_updates" >&2
    exit 1
fi

if [[ -z "$official_updates" && -z "$aur_updates" ]]; then
    "$HOME/.local/bin/update-dms-overlay" || echo "DMS overlay update failed. Check the message above." >&2
    printf 'Arch is up to date. No packages are pending.\n'
    exit 0
fi

if [[ -n "$official_updates" ]]; then
    printf '\nArch repositories\n%s\n' "$official_updates"
fi
if [[ -n "$aur_updates" ]]; then
    printf '\nAUR\n%s\n' "$aur_updates"
fi

read -r -p $'\nInstall the listed updates? [y/N] ' answer || cancel_before_install
[[ "${answer,,}" == y || "${answer,,}" == yes ]] || cancel_before_install

trap - INT
if [[ -n "$aur_updates" ]]; then
    /usr/bin/paru -Syu --noconfirm
else
    /usr/bin/sudo /usr/bin/pacman -Syu --noconfirm
fi
result=$?
if (( result == 0 )); then
    "$HOME/.local/bin/update-dms-overlay" || echo "DMS overlay update failed. Check the message above." >&2
    "$HOME/.local/bin/clean-paru-cache" --apply || echo "Could not clean the Paru cache." >&2
    printf '\nArch packages updated.\n'
else
    printf '\nArch update failed with exit code %d. Review the output above.\n' "$result" >&2
fi
exit "$result"
