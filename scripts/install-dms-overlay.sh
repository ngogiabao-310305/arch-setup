#!/usr/bin/env bash
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
source "$repo/lib/common.sh"
(( EUID != 0 )) || die 'Run this script as your desktop user.'
[[ $# == 0 ]] || die 'Usage: bash scripts/install-dms-overlay.sh'
# The UI version is pinned independently of the installed launcher.
ui_tag=v2.2.1
revision=52f8e6d44ec9b71078787df55e31fa548709e003
launcher=$(dms version) || die 'Could not determine the Dux Shell version.'
case "$launcher" in
    "dms $ui_tag") ;;
    *) die "Expected dms $ui_tag, found $launcher." ;;
esac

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
git -c advice.detachedHead=false clone --depth 1 --branch "$ui_tag" \
    https://github.com/duxlabs-dev/dux-shell.git "$scratch/source"
[[ "$(git -C "$scratch/source" rev-parse HEAD)" == "$revision" ]] ||
    die 'The upstream Dux Shell revision does not match the pinned release.'
git -C "$scratch/source" submodule update --init --depth 1 -- dux-qml-common
ui=$scratch/source/quickshell
[[ -L "$ui/DCommon" && -d "$scratch/source/dux-qml-common/DCommon" && -f "$ui/shell.qml" ]] || die 'The Dux Shell source tree is incomplete.'
rm -- "$ui/DCommon"
cp -a -- "$scratch/source/dux-qml-common/DCommon" "$ui/DCommon"
# Materialize the shared controls before applying their style changes.
patch -s -d "$ui" -p1 --forward --batch --fuzz=0 < "$repo/templates/dms-overlay/layout.patch"
[[ -f "$ui/Modules/ControlCenter/Widgets/AirplaneModeTile.qml" ]] || die 'Missing airplane mode widget.'
mv -T --no-clobber -- "$ui" "$dest"
[[ ! -e $ui && -f "$dest/shell.qml" ]] || die 'Could not install the DMS overlay.'
{
    printf '%s\n' '[Service]'
    printf 'Environment="DMS_SHELL_DIR=%s"\n' "$dest"
} > "$scratch/local-settings-layout.conf"
cp --no-clobber -- "$scratch/local-settings-layout.conf" "$override"
cmp -s -- "$scratch/local-settings-layout.conf" "$override" || die 'The DMS service override already exists.'
if [[ ${ARCH_SETUP_STAGE_ONLY:-0} != 1 ]]; then systemctl --user daemon-reload; fi
printf '%s\n' "Dux Shell $ui_tag overlay installed for $launcher. Restart dms.service when ready."
