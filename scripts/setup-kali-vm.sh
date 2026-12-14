#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C
repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
source "$repo/lib/common.sh"

if [[ ${1:-} == --help ]]; then
    printf '%s\n' 'Usage: bash scripts/setup-kali-vm.sh OFFICIAL-QEMU-ARCHIVE.7z VERIFIED-SHA256' \
        'Verify the signed checksum list from Kali before copying the archive hash.'
    exit 0
fi
(( EUID != 0 )) || die 'Run as a regular user with libvirt access.'
[[ $# == 2 && $2 =~ ^[[:xdigit:]]{64}$ ]] || die 'Specify an official Kali .7z archive and its verified SHA-256.'
archive=$(realpath -e -- "$1")
[[ -f $archive && $archive == *.7z ]] || die 'The Kali archive is missing.'
actual=$(sha256sum -- "$archive")
[[ ${actual%% *} == "${2,,}" ]] || die 'The archive does not match the verified checksum.'
for bin in virsh virt-install qemu-img 7z jq; do
    command -v "$bin" >/dev/null || die "Missing dependency: $bin"
done

uri=qemu:///system
name=kali
target=/var/lib/libvirt/images/$name.qcow2
sudo systemctl start libvirtd.socket
domains=$(virsh -c "$uri" list --all --name)
if grep -Fxq "$name" <<<"$domains" || sudo test -e "$target"; then
    die "A VM or disk named $name already exists."
fi

scratch=$(mktemp -d)
stage=
trap 'rm -rf -- "$scratch"; if [[ -n "$stage" ]]; then sudo rm -f -- "$stage"; fi' EXIT
7z x -y -o"$scratch" -- "$archive" >/dev/null
mapfile -d '' -t images < <(find "$scratch" -type f -name '*.qcow2' -print0)
(( ${#images[@]} == 1 )) || die 'Expected a single QCOW2 image.'
qemu-img info --output=json -- "${images[0]}" |
    jq -e '.format == "qcow2" and (has("backing-filename") | not)' >/dev/null ||
    die 'Expected a standalone QCOW2 disk.'
stage=$(sudo mktemp --tmpdir=/var/lib/libvirt/images .kali-import.XXXXXXXX)
sudo cp --reflink=auto --sparse=always -- "${images[0]}" "$stage"
sudo mv -T --no-clobber -- "$stage" "$target"
if sudo test -e "$stage"; then die 'The VM disk destination already exists.'; fi
stage=

virt-install --connect "$uri" --name "$name" --memory 4096 --vcpus 2 \
    --cpu host-passthrough --osinfo debian12 \
    --disk "path=$target,format=qcow2,bus=virtio,discard=unmap" --network type=user,model=virtio \
    --graphics spice,listen=none --video virtio \
    --channel unix,target.type=virtio,target.name=org.qemu.guest_agent.0 \
    --import --noautoconsole

printf '%s\n' 'Open kali in virt-manager and set a new guest password.' \
    'Install and start qemu-guest-agent inside Kali if you want dashboard updates.' \
    'Inside Kali, enable periodic disk trimming with sudo systemctl enable --now fstrim.timer' \
    'After first setup, shut down Kali normally and create a snapshot in virt-manager.'
