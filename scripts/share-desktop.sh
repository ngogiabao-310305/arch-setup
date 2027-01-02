#!/usr/bin/env bash
set -euo pipefail
repo=$(cd -- "$(dirname -- "$0")/.." && pwd)
cd "$repo"
base=/usr/local/share/arch-setup
(( EUID != 0 )) || { echo 'Run as a normal administrator, without sudo.' >&2; exit 1; }
umask 022

prepare() {
    local out=$1 build=$2 pkg path
    mkdir -p "$out"/{links,defaults}
    # Never publish untracked backups, caches or personal edits from a Stow checkout.
    git archive HEAD dotfiles/{bin,dms,hypr,xkb} | tar -x -C "$out"
    for pkg in bin dms hypr xkb; do
        for path in "$out/dotfiles/$pkg"/dot-*; do
            mkdir -p "$out/links/.${path##*/dot-}"
            cp -R "$path/." "$out/links/.${path##*/dot-}/"
        done
    done
    rm -r -- "$out/dotfiles"
    install -Dm644 templates/dms-overlay/layout.patch "$out/links/.local/share/arch-setup/dms/layout.patch"
    local config=$out/defaults/.config
    mkdir -p "$config"/{hypr/dms,dms,fcitx5}
    cp templates/hypr-dms/*.lua "$config/hypr/dms/"
    sed -i 's/{{TERMINAL_COMMAND}}/ghostty/g' "$config/hypr/dms/binds.lua"
    cp templates/dms-settings.json "$config/dms/settings.json"
    cp templates/dms-plugin-settings.json "$config/dms/plugin_settings.json"
    cp templates/fcitx5-config "$config/fcitx5/config"
    cp templates/fcitx5-profile "$config/fcitx5/profile"
    mkdir -p "$config/hypr/user"
    mv "$out/links/.config/hypr/user/look.lua" "$config/hypr/user/look.lua"
    mkdir -p "$out/links/.local"
    cp -R "$build/.local/lib" "$out/links/.local/"
    if [[ -f "$build/.local/share/dms-local-layout/shell.qml" ]]; then
        cp -R "$build/.local/share/dms-local-layout" "$out/overlay"
        mkdir -p "$config/systemd/user/dms.service.d"
        printf '[Service]\nEnvironment="DMS_SHELL_DIR=%s/current/overlay"\n' "$base" > "$config/systemd/user/dms.service.d/local-settings-layout.conf"
    fi
    cp scripts/shared-profile.py "$out/"
    if [[ -n $(find "$out" ! -type f ! -type d -print -quit) ]]; then
        echo 'Unexpected links or special files in shared profile' >&2
        exit 1
    fi
    chmod -R u=rwX,go=rX "$out"
}

case ${1:-} in
    --undo)
        shift
        for account in "$@"; do
            sudo -H -u "$account" python3 -I "$base/current/shared-profile.py" --undo
        done
        if (( $# == 0 )); then sudo python3 -I "$base/current/shared-profile.py" --undo; fi
        exit ;;
esac
sessions=$(loginctl list-sessions --no-legend)
for account in "$@"; do
    [[ $account =~ ^[a-z_][a-z0-9_-]*$ ]] && (( $(id -u "$account") >= 1000 )) || exit 2
    if awk -v u="$account" '$3==u {found=1} END {exit !found}' <<< "$sessions"; then
        echo "Sign out $account first." >&2
        exit 1
    fi
done
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
build=$scratch/build
mkdir "$build"
for plugin in workspace-wheel native-frame window-wheel-zoom float-drag; do
    HOME=$build bash "scripts/build-$plugin.sh"
done
ARCH_SETUP_STAGE_ONLY=1 XDG_DATA_HOME=$build/.local/share XDG_CONFIG_HOME=$build/.config \
    bash scripts/install-dms-overlay.sh || { echo 'DMS overlay failed. No shared changes applied.' >&2; exit 1; }
prepare "$scratch/profile" "$build"
sudo install -d -m 755 "$base"
release=$(sudo mktemp -d "$base/release.XXXXXXXX")
sudo cp -R --no-preserve=ownership "$scratch/profile/." "$release/"
sudo chmod -R u=rwX,go=rX "$release"
sudo ln -s "$release" "$release.next"
sudo mv -Tf "$release.next" "$base/current"
for account in "$@"; do
    sudo -H -u "$account" python3 -I "$base/current/shared-profile.py"
done
sudo python3 -I "$base/current/shared-profile.py"
echo "Installed $release. Sign in to Hyprland."
