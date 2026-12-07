#!/usr/bin/env bash
set -euo pipefail
umask 077

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
source "$repo/lib/common.sh"

usage() {
    cat <<'EOF'
Usage:
  bash scripts/secure-boot.sh --status
  sudo bash scripts/secure-boot.sh --prepare [--primary /EFI/Arch/arch-lts.efi]
  sudo bash scripts/secure-boot.sh --prepare --primary /EFI/.../arch-lts.efi --manage-fallback

Prepare a signed Arch LTS UKI and install its mkinitcpio hook. Enroll the
public certificate and select the primary path in your firmware.
--manage-fallback adopts an existing fallback signed by the same certificate.
EOF
}

action=status
primary=/EFI/Arch/arch-lts.efi
manage_fallback=0
while (( $# )); do
    case $1 in
        --status) action=status ;;
        --prepare) action=prepare ;;
        --primary) (( $# >= 2 )) || die 'Missing EFI path.'; primary=$2; shift ;;
        --manage-fallback) manage_fallback=1 ;;
        -h|--help) usage; exit 0 ;;
        *) die "Unknown option: $1" ;;
    esac
    shift
done

[[ -d /sys/firmware/efi/efivars ]] || die 'Boot in UEFI mode first.'
if [[ $action == status ]]; then
    bootctl --no-pager status
    efibootmgr
    df -h /boot /sys/firmware/efi/efivars
    exit 0
fi

(( EUID == 0 )) || die 'Run --prepare with sudo from your installed Arch system.'
[[ $primary =~ ^/EFI/[[:alnum:]_.-]+/[[:alnum:]_.-]+[.]efi$ ]] ||
    die 'Use a path such as /EFI/Arch/arch-lts.efi.'
[[ $(findmnt -nro FSTYPE --mountpoint /boot) == vfat ]] || die 'Mount the ESP at /boot.'
esp=$(findmnt -nro SOURCE --mountpoint /boot)
partuuid=$(lsblk -dnro PARTUUID -- "$esp")
[[ $partuuid =~ ^[[:xdigit:]-]{36}$ ]] || die 'Could not identify the GPT EFI partition.'
for bin in openssl objcopy sbsign sbverify mkinitcpio; do
    command -v "$bin" >/dev/null || die "Missing $bin. Install openssl, binutils and sbsigntools."
done

state=/etc/secure-boot-arch
install -d -m 700 "$state"
if [[ ! -f $state/db.key && ! -f $state/db.crt ]]; then
    secure_boot=/sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c
    [[ $(od -An -j4 -N1 -tu1 "$secure_boot" | tr -d '[:space:]') == 0 ]] ||
        die 'Secure Boot is on and this installation has no matching signing key.'
    keys=$(mktemp -d --tmpdir="$state")
    trap 'rm -rf -- "$keys"' EXIT
    openssl req -new -x509 -newkey rsa:3072 -sha256 -nodes -days 3650 \
        -subj '/CN=Arch Linux Local UKI/' -keyout "$keys/db.key" -out "$keys/db.crt"
    install -m 600 "$keys/db.key" "$keys/db.crt" "$state/"
fi
[[ -s $state/db.key && -s $state/db.crt ]] || die 'The signing key pair is incomplete.'

save_once() {
    local name=$1 value=$2
    if [[ -e $state/$name ]]; then
        [[ $(<"$state/$name") == "$value" ]] || die "Existing $state/$name differs."
    else
        printf '%s\n' "$value" > "$state/$name"
    fi
}

if [[ ! -s $state/cmdline ]]; then
    read -r -a args < /proc/cmdline
    cmdline=()
    for token in "${args[@]}"; do
        case $token in BOOT_IMAGE=*|initrd=*) ;; *) cmdline+=("$token") ;; esac
    done
    [[ " ${cmdline[*]} " =~ rd[.]luks[.]name=[[:xdigit:]-]+=cryptroot[[:space:]] ]] ||
        die 'Boot the installed encrypted Arch system before preparing its UKI.'
    save_once cmdline "${cmdline[*]}"
fi
if (( manage_fallback )); then
    sbverify --cert "$state/db.crt" /boot/EFI/BOOT/BOOTX64.EFI ||
        die 'The fallback must already be signed by the local certificate.'
fi
save_once primary "$primary"
save_once esp-partuuid "$partuuid"
version=$(pacman -Qlq linux-lts | sed -nE 's@^/usr/lib/modules/([^/]+)/pkgbase$@\1@p')
[[ $version =~ ^[0-9][0-9A-Za-z._+-]*-lts$ ]] || die 'Could not identify the installed LTS kernel.'

hook=$repo/system/mkinitcpio/post/90-arch-lts-uki
ARCH_LTS_UKI_CHECK_ONLY=1 KERNELVERSION="$version" bash "$hook" /boot/vmlinuz-linux-lts /boot/initramfs-linux-lts.img
if (( manage_fallback )); then touch "$state/manage-fallback"; fi
KERNELVERSION="$version" bash "$hook" /boot/vmlinuz-linux-lts /boot/initramfs-linux-lts.img
install -D -m 700 "$hook" /etc/initcpio/post/90-arch-lts-uki
openssl x509 -in "$state/db.crt" -outform DER -out "/boot$(dirname -- "$primary")/ArchBoot.cer"
sync -f /boot
printf 'Signed UKI: %s\nPublic certificate: %s/ArchBoot.cer\n' "$primary" "$(dirname -- "$primary")"
printf '%s\n' 'Use the firmware menus to add the boot path and append the certificate to db if needed.'
