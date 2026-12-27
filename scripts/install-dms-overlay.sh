#!/usr/bin/env bash
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
source "$repo/lib/common.sh"
(( EUID != 0 )) || die 'Run this script as your desktop user.'
[[ $# == 0 ]] || die 'Usage: bash scripts/install-dms-overlay.sh'
data=${XDG_DATA_HOME:-"$HOME/.local/share"}
config=${XDG_CONFIG_HOME:-"$HOME/.config"}
dest=$data/dms-local-layout
override=$config/systemd/user/dms.service.d/local-settings-layout.conf
if [[ -e $dest || -L $dest || -e $override || -L $override ]]; then
    die 'A DMS overlay already exists. Back it up before installing a new copy.'
fi

mkdir -p -- "$data" "$(dirname -- "$override")"
scratch=$(mktemp -d --tmpdir="$data" .dms-overlay.XXXXXXXX)
trap 'rm -rf -- "$scratch"' EXIT
ui=$scratch/ui
python3 "$repo/dotfiles/bin/dot-local/bin/update-dms-overlay" --build "$ui" \
    --patch "$repo/templates/dms-overlay/layout.patch"
ui_tag=$(<"$ui/.arch-setup-version")
install -Dm644 "$repo/templates/dms-overlay/layout.patch" "$data/arch-setup/dms/layout.patch"
mv -T --no-clobber -- "$ui" "$dest"
[[ ! -e $ui && -f "$dest/shell.qml" ]] || die 'Could not install the DMS overlay.'
{
    printf '%s\n' '[Service]'
    printf 'Environment="DMS_SHELL_DIR=%s"\n' "$dest"
} > "$scratch/local-settings-layout.conf"
cp --no-clobber -- "$scratch/local-settings-layout.conf" "$override"
cmp -s -- "$scratch/local-settings-layout.conf" "$override" || die 'The DMS service override already exists.'
if [[ ${ARCH_SETUP_STAGE_ONLY:-0} != 1 ]]; then systemctl --user daemon-reload; fi
printf '%s\n' "Dux Shell $ui_tag overlay installed. Restart dms.service when ready."
