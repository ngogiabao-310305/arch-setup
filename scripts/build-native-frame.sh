#!/usr/bin/env bash
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
source "$repo/lib/common.sh"
(( EUID != 0 )) || die 'Build as your desktop user.'
[[ $# -le 1 ]] || die 'Usage: bash scripts/build-native-frame.sh [OUTPUT-DIRECTORY]'
output=${1:-"$HOME/.local/lib/hypr-window-controls"}
mkdir -p "$output"
output=$(realpath -- "$output")
read -r -a cflags <<< "$(pkg-config --cflags hyprland)"
[[ ${#cflags[@]} -gt 0 ]] || die 'Hyprland headers and pkg-config are required.'

temporary=$(mktemp --tmpdir="$output" .native-frame.XXXXXXXX)
trap 'rm -f -- "$temporary"' EXIT
c++ -std=c++26 -O2 -shared -fPIC "${cflags[@]}" \
    "$repo/plugins/native-frame/native-frame.cpp" -o "$temporary"
chmod 755 "$temporary"
mv -T -- "$temporary" "$output/native-frame-current.so"
printf 'Built %s\n' "$output/native-frame-current.so"
