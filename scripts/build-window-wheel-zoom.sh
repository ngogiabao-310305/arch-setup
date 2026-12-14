#!/usr/bin/env bash
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
source "$repo/lib/common.sh"
(( EUID != 0 )) || die 'Build as your desktop user.'
[[ $# -le 1 ]] || die 'Usage: bash scripts/build-window-wheel-zoom.sh [OUTPUT-DIRECTORY]'
command -v c++ >/dev/null || die 'A C++ compiler is required.'
command -v pkg-config >/dev/null || die 'pkg-config is required.'
flags=$(pkg-config --cflags hyprland libeis-1.0) ||
    die 'Hyprland and libei headers are required.'
read -r -a cflags <<< "$flags"

output=${1:-"$HOME/.local/lib/hypr-window-controls"}
mkdir -p -- "$output"
output=$(realpath -- "$output")
temporary=$(mktemp --tmpdir="$output" .window-wheel-zoom.XXXXXXXX)
trap 'rm -f -- "$temporary"' EXIT
c++ -std=c++23 -O2 -fno-gnu-unique -shared -fPIC "${cflags[@]}" \
    "$repo/plugins/window-wheel-zoom/window-wheel-zoom.cpp" -o "$temporary"
chmod 755 "$temporary"
mv -T -- "$temporary" "$output/window-wheel-zoom.so"
printf 'Built %s\n' "$output/window-wheel-zoom.so"
