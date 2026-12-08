#!/usr/bin/env bash
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
source "$repo/lib/common.sh"
(( EUID != 0 )) || die 'Build as your desktop user.'
[[ $# -le 1 ]] || die 'Usage: bash scripts/build-workspace-wheel.sh [OUTPUT-DIRECTORY]'
command -v c++ >/dev/null || die 'A C++ compiler is required.'
command -v pkg-config >/dev/null || die 'pkg-config is required.'
flags=$(pkg-config --cflags hyprland libeis-1.0) ||
    die 'Hyprland and libei headers are required.'
read -r -a cflags <<< "$flags"

output=${1:-"$HOME/.local/lib/hypr-workspace-wheel"}
mkdir -p -- "$output"
output=$(realpath -- "$output")
temporary=$(mktemp --tmpdir="$output" .workspace-wheel.XXXXXXXX)
trap 'rm -f -- "$temporary"' EXIT
c++ -std=c++26 -O2 -shared -fPIC "${cflags[@]}" \
    "$repo/plugins/workspace-wheel/workspace-wheel.cpp" -o "$temporary"
chmod 755 "$temporary"
mv -T -- "$temporary" "$output/workspace-wheel.so"
printf 'Built %s\n' "$output/workspace-wheel.so"
