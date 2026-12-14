#!/usr/bin/env bash
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
source "$repo/lib/common.sh"
(( EUID != 0 )) || die 'Build as your desktop user.'
[[ $# -le 1 ]] || die 'Usage: bash scripts/build-native-frame.sh [OUTPUT-DIRECTORY]'
flags=$(pkg-config --cflags hyprland libeis-1.0 cairo) ||
    die 'Hyprland, libei and Cairo headers are required.'
read -r -a cflags <<< "$flags"
read -r -a cairo_libs <<< "$(pkg-config --libs cairo)"

output=${1:-"$HOME/.local/lib/hypr-window-controls"}
mkdir -p -- "$output"
output=$(realpath -- "$output")
temporary=$(mktemp -d --tmpdir="$output" .native-frame.XXXXXXXX)
trap 'rm -f -- "$temporary/native-frame-current.so" "$temporary/inline-controls.so"; rmdir -- "$temporary"' EXIT

# Build both before replacing either file. The inline buttons use the native minimize handler.
common=(-std=c++23 -O2 -fno-gnu-unique -shared -fPIC "${cflags[@]}")
c++ "${common[@]}" "$repo/plugins/native-frame/native-frame.cpp" -o "$temporary/native-frame-current.so"
c++ "${common[@]}" "$repo/plugins/inline-controls/inline-controls.cpp" "${cairo_libs[@]}" -o "$temporary/inline-controls.so"
for name in native-frame-current.so inline-controls.so; do
    chmod 755 "$temporary/$name"
    mv -T -- "$temporary/$name" "$output/$name"
    printf 'Built %s\n' "$output/$name"
done
