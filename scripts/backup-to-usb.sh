#!/usr/bin/env bash
# Create and read-verify an encrypted archive on a mounted USB data partition.
set -euo pipefail
umask 077

usage() {
    printf '%s\n' 'Usage: bash scripts/backup-to-usb.sh DESTINATION [config|personal|efi]' \
        'Run as your normal user. EFI mode uses sudo to read /boot.'
}
if [[ ${1:-} == --help ]]; then usage; exit 0; fi
if (( $# < 1 || $# > 2 || EUID == 0 )); then usage >&2; exit 2; fi
mode=${2:-personal}
destination=$(realpath -e -- "$1")
[[ -d $destination && -w $destination ]] || { echo 'The destination must be writable.' >&2; exit 1; }
partition=$(findmnt -nro SOURCE --target "$destination")
partition=${partition%%\[*}
ancestors=$(lsblk -snro TRAN -- "$partition")
filesystem=$(findmnt -nro FSTYPE --target "$destination")
parttype=$(lsblk -dnro PARTTYPE -- "$partition")
if ! grep -Fxq usb <<<"$ancestors" || [[ $filesystem == iso9660 || $parttype == 0xef ||
    ${parttype,,} == c12a7328-f81f-11d2-ba4b-00a0c93ec93b ]]; then
    echo 'Choose a data partition on an external USB drive.' >&2
    exit 1
fi

case $mode in
    config|personal)
        files=()
        extra=()
        if [[ $mode == personal ]]; then
            extra=(Desktop Documents Downloads Pictures Videos Music Projects Datasets Labs)
        fi
        # Preserve the Stow targets as well as the symlinks.
        for relative in "${extra[@]}" arch-setup \
            .config/ghostty .config/fcitx5 .config/xkb .local/state/dms/session.json \
            .local/lib/hypr-window-controls .local/lib/hypr-workspace-wheel \
            .local/bin/update-dms-overlay .local/bin/hypr-go-to-workspace .local/bin/bibata-cursor-color \
            .config/dms .config/hypr .config/qt6ct .config/dolphinrc .config/kdeglobals \
            .config/autostart .config/systemd/user .local/share/dms-local-layout .local/share/arch-setup/dms; do
            [[ -e "$HOME/$relative" ]] && files+=("$relative")
        done
        (( ${#files[@]} )) || { echo 'No personal files found.' >&2; exit 1; }
        required=$(du -scB1 -- "${files[@]/#/$HOME/}" | tail -1 | cut -f1)
        archive=(tar --one-file-system --sparse -C "$HOME" -czf - -- "${files[@]}")
        ;;
    efi)
        [[ $(findmnt -nro FSTYPE --mountpoint /boot) == vfat ]] ||
            { echo 'Mount the EFI System Partition at /boot.' >&2; exit 1; }
        sudo -v
        required=$(df -B1 --output=used /boot | tail -1)
        archive=(sudo -n tar --one-file-system -C /boot -czf - .)
        ;;
    *) usage >&2; exit 2 ;;
esac

available=$(df -B1 --output=avail "$destination" | tail -1)
(( available > required )) || { echo 'Insufficient free space on the USB drive.' >&2; exit 1; }
if [[ $filesystem == vfat ]] && (( required > 4294967295 )); then
    echo 'Use a data partition that supports files larger than 4 GiB.' >&2
    exit 1
fi
partial=$(mktemp --tmpdir="$destination" ".arch-$mode-$(date +%F_%H%M%S).XXXXXXXX.partial")
trap 'rm -f -- "$partial"' EXIT
name=${partial##*/}
name=${name#.}
final=$destination/${name%.partial}.tar.gz.gpg
echo 'Choose an encryption passphrase in GPG. Keep it for recovery.'
"${archive[@]}" | gpg --yes --symmetric --cipher-algo AES256 --no-symkey-cache --output "$partial"
echo 'Enter the same passphrase to verify the archive.'
gpg --decrypt --no-symkey-cache "$partial" | tar -tzf - >/dev/null
mv -T --no-clobber -- "$partial" "$final"
[[ ! -e "$partial" && -s "$final" ]]
sync -f "$destination"
printf 'Verified backup: %s\n' "$final"
