#!/usr/bin/env bash
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
source "$repo/lib/common.sh"
(( EUID != 0 )) || die 'Run this script as your desktop user.'
[[ $# == 0 ]] || die 'Usage: bash scripts/install-dms-overlay.sh'
version=v2.1.2
revision=43255a46ea01e9d0de1fe8ce9897c0d71566b2a8
[[ "$(dms version)" == "dms $version" ]] || die "The overlay requires Dux Shell $version."

data=${XDG_DATA_HOME:-"$HOME/.local/share"}
config=${XDG_CONFIG_HOME:-"$HOME/.config"}
dest=$data/dms-local-layout
override=$config/systemd/user/dms.service.d/local-settings-layout.conf
if [[ -e $dest || -e $override ]]; then
    die 'A DMS overlay already exists. Back it up before installing a new copy.'
fi

mkdir -p -- "$data" "$(dirname -- "$override")"
scratch=$(mktemp -d --tmpdir="$data" .dms-overlay.XXXXXXXX)
trap 'rm -rf -- "$scratch"' EXIT
git -c advice.detachedHead=false clone --depth 1 --branch "$version" --recurse-submodules \
    https://github.com/duxlabs-dev/dux-shell.git "$scratch/source"
[[ "$(git -C "$scratch/source" rev-parse HEAD)" == "$revision" ]] ||
    die 'The upstream Dux Shell revision does not match the pinned release.'
ui=$scratch/source/quickshell
patch -s -d "$ui" -p1 --forward --batch < "$repo/templates/dms-overlay/layout.patch"
[[ -d "$ui/DCommon" && -f "$ui/shell.qml" ]] || die 'The Dux Shell source tree is incomplete.'
rm -- "$ui/DCommon"
cp -a -- "$scratch/source/dux-qml-common/DCommon" "$ui/DCommon"
mv -T --no-clobber -- "$ui" "$dest"
[[ ! -e $ui && -f "$dest/shell.qml" ]] || die 'Could not install the DMS overlay.'
{
    printf '%s\n' '[Service]'
    printf 'Environment="DMS_SHELL_DIR=%s"\n' "$dest"
} > "$scratch/local-settings-layout.conf"
cp --no-clobber -- "$scratch/local-settings-layout.conf" "$override"
cmp -s -- "$scratch/local-settings-layout.conf" "$override" || die 'The DMS service override already exists.'
systemctl --user daemon-reload
printf '%s\n' "Dux Shell $version overlay installed. Restart dms.service when ready."
