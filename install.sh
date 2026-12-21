#!/usr/bin/env bash
# =============================================================================
# Stage 1: install the encrypted Arch base system from ArchISO.
# =============================================================================
set -Eeuo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$REPO_DIR/lib/common.sh"
# shellcheck source=lib/hardware.sh
source "$REPO_DIR/lib/hardware.sh"

GRUB_NVRAM_OPTION=""
for arg in "$@"; do
    case "$arg" in
        --dry-run) DRY_RUN=1 ;;
        --no-nvram) GRUB_NVRAM_OPTION=--no-nvram ;;
        -h|--help) printf '%s\n' 'Usage: bash install.sh [--dry-run] [--no-nvram]' 'Run from ArchISO on an unused internal disk.'; exit 0 ;;
        *) die "Unknown option: $arg" ;;
    esac
done
export DRY_RUN

trap 'err "Error on line $LINENO: $BASH_COMMAND"; err "See log: /tmp/arch-setup-install.log"' ERR
start_logging /tmp/arch-setup-install.log

TIMEZONE="Asia/Ho_Chi_Minh"
KEYMAP="us"
LOCALES=("en_US.UTF-8 UTF-8" "vi_VN.UTF-8 UTF-8")
LANG_DEFAULT="en_US.UTF-8"
EFI_SIZE="1G"
MNT="/mnt"
BTRFS_OPTS="noatime,compress=zstd:1"

# -----------------------------------------------------------------------------
step "1/8 Check the live environment"
# -----------------------------------------------------------------------------
[[ $EUID -eq 0 ]] || die "Run this as root from the Arch live environment."
[[ -d /sys/firmware/efi/efivars ]] || die "Boot the installation media in UEFI mode."
ok "UEFI boot detected"
if [[ -z "$GRUB_NVRAM_OPTION" && $(stat -f -c %a /sys/firmware/efi/efivars) == 0 ]]; then
    [[ $DRY_RUN == 1 ]] || die 'UEFI reports no writable NVRAM space. Review the --no-nvram procedure before proceeding.'
    warn 'UEFI reports no writable NVRAM space. A normal installation would stop here.'
fi
has_internet || die "Connect to the internet first. Use iwctl for Wi-Fi."
ok "Internet connection verified"
CPU_VENDOR="$(grep -m1 -o -E 'GenuineIntel|AuthenticAMD' /proc/cpuinfo || true)"
case "$CPU_VENDOR" in
    GenuineIntel) UCODE="intel-ucode" ;;
    AuthenticAMD) UCODE="amd-ucode" ;;
    *) UCODE=""; warn "Unknown CPU vendor; skipping microcode." ;;
esac
[[ -n "$UCODE" ]] && ok "CPU: $CPU_VENDOR → install $UCODE"

# -----------------------------------------------------------------------------
step "2/8 Select an installation disk"
# -----------------------------------------------------------------------------
eligible_disks="$(installation_disks)" || die "Could not identify the ArchISO disk or disk state. Boot from the installation media."
[[ -n "$eligible_disks" ]] || die "No unmounted internal installation disk was found."
mapfile -t DISKS <<<"$eligible_disks"

echo "Eligible disks:"
for i in "${!DISKS[@]}"; do
    d="${DISKS[$i]}"
    printf '  %d) %-15s %8s  %s\n' "$((i+1))" "$d" "$(lsblk -dno SIZE "$d")" "$(lsblk -dno MODEL "$d" | xargs)"
done
DISK=""
while [[ -z "$DISK" ]]; do
    read -r -p "Enter the installation disk number: " choice || die "Disk selection canceled."
    for i in "${!DISKS[@]}"; do
        if [[ "$choice" == "$((i+1))" ]]; then
            DISK="${DISKS[i]}"
            break
        fi
    done
    [[ -n "$DISK" ]] && break
    echo "Invalid selection."
done

if [[ "$DISK" =~ [0-9]$ ]]; then P="${DISK}p"; else P="${DISK}"; fi
PART_EFI="${P}1"
PART_ROOT="${P}2"

# -----------------------------------------------------------------------------
step "3/8 Configure the new system"
# -----------------------------------------------------------------------------
HOSTNAME_NEW="$(ask_text "Hostname" "arch-laptop")"
[[ "$HOSTNAME_NEW" =~ ^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?$ ]] || die "Invalid hostname."
USERNAME="$(ask_text "Username (lowercase ASCII)" "arch")"
[[ "$USERNAME" =~ ^[a-z_][a-z0-9_-]*$ ]] || die "Invalid username: $USERNAME"
echo
info "This password is used for sign-in and sudo."
USER_PASS="$(ask_secret "Password for $USERNAME")"
echo
info "Enter the LUKS passphrase you will use at startup."
warn "Keep the LUKS passphrase securely. You need it to unlock the disk."
LUKS_PASS="$(ask_secret "Disk encryption passphrase")"

# -----------------------------------------------------------------------------
step "4/8 Confirm the target disk"
# -----------------------------------------------------------------------------
cat <<EOF

  Disk       : $DISK  ($(lsblk -dno SIZE "$DISK"), $(lsblk -dno MODEL "$DISK" | xargs))
  Partitions : $PART_EFI (EFI $EFI_SIZE, FAT32)  +  $PART_ROOT (LUKS2 → btrfs)
  Hostname   : $HOSTNAME_NEW
  User       : $USERNAME  (root login will be locked; use sudo)
  Time zone  : $TIMEZONE
  Mode       : $([[ "$DRY_RUN" == "1" ]] && echo "DRY RUN" || echo "INSTALL")

EOF
warn "All data on $DISK will be permanently erased."
read -r -p "Type YES in uppercase to proceed: " confirm
[[ "$confirm" == "YES" ]] || die "Canceled before changing the disk."

eligible_disks="$(installation_disks)" || die "Could not recheck disk eligibility. Canceled."
grep -Fxq -- "$DISK" <<<"$eligible_disks" || die "The selected disk is no longer eligible. Canceled."
run timedatectl set-ntp true
ok "Network time synchronization enabled"

# -----------------------------------------------------------------------------
step "5/8 Partition the disk and configure LUKS and Btrfs"
# -----------------------------------------------------------------------------
run_sh "umount -R $MNT 2>/dev/null || true"
run_sh "cryptsetup close cryptroot 2>/dev/null || true"

run wipefs -af "$DISK"
run sgdisk --zap-all "$DISK"
run sgdisk -n1:0:+"$EFI_SIZE" -t1:ef00 -c1:EFI "$DISK"
run sgdisk -n2:0:0 -t2:8309 -c2:cryptroot "$DISK"
run partprobe "$DISK"
run sleep 2
ok "Partitions created"

run mkfs.fat -F32 -n EFI "$PART_EFI"

if [[ "$DRY_RUN" == "1" ]]; then
    info "[dry-run] cryptsetup luksFormat --type luks2 $PART_ROOT  (passphrase supplied privately)"
    info "[dry-run] cryptsetup open $PART_ROOT cryptroot"
else
    printf '%s' "$LUKS_PASS" | cryptsetup luksFormat --type luks2 --batch-mode --key-file - "$PART_ROOT"
    printf '%s' "$LUKS_PASS" | cryptsetup open --allow-discards --persistent --key-file - "$PART_ROOT" cryptroot
fi
ok "LUKS2 system partition prepared"

run mkfs.btrfs -f -L arch /dev/mapper/cryptroot
run mount /dev/mapper/cryptroot "$MNT"
# Subvolume:
for sv in @ @home @snapshots @var_log @pkg @vms @docker; do
    run btrfs subvolume create "$MNT/$sv"
done
run umount "$MNT"

run mount -o "$BTRFS_OPTS,subvol=@" /dev/mapper/cryptroot "$MNT"
run mkdir -p "$MNT"/{boot,home,.snapshots,var/log,var/cache/pacman/pkg,var/lib/libvirt/images,var/lib/docker}
run mount -o "$BTRFS_OPTS,subvol=@home"      /dev/mapper/cryptroot "$MNT/home"
run mount -o "$BTRFS_OPTS,subvol=@snapshots" /dev/mapper/cryptroot "$MNT/.snapshots"
run mount -o "$BTRFS_OPTS,subvol=@var_log"   /dev/mapper/cryptroot "$MNT/var/log"
run mount -o "$BTRFS_OPTS,subvol=@pkg"       /dev/mapper/cryptroot "$MNT/var/cache/pacman/pkg"
run mount -o "$BTRFS_OPTS,subvol=@vms"       /dev/mapper/cryptroot "$MNT/var/lib/libvirt/images"
run mount -o "$BTRFS_OPTS,subvol=@docker"    /dev/mapper/cryptroot "$MNT/var/lib/docker"
run chattr +C "$MNT/var/lib/libvirt/images"
run mount -o fmask=0077,dmask=0077 "$PART_EFI" "$MNT/boot"
ok "Btrfs subvolumes mounted"

# -----------------------------------------------------------------------------
step "6/8 Install the base system with pacstrap"
# -----------------------------------------------------------------------------
run reflector --country Vietnam,Singapore,Japan --protocol https --latest 15 --sort rate --save /etc/pacman.d/mirrorlist || warn "Reflector failed. Using the existing mirror list."
run_sh "sed -i 's/^#ParallelDownloads.*/ParallelDownloads = 5/' /etc/pacman.conf"

mapfile -t BASE_PKGS < <(read_pkg_list "$REPO_DIR/packages/base.txt")
[[ -n "$UCODE" ]] && BASE_PKGS+=("$UCODE")
run pacstrap -K "$MNT" "${BASE_PKGS[@]}"
ok "Prepared ${#BASE_PKGS[@]} base packages"

run_sh "genfstab -U $MNT | sed -E 's/,subvolid=[0-9]+//; s/subvolid=[0-9]+,//' >> $MNT/etc/fstab"
ok "Prepared /etc/fstab"

# -----------------------------------------------------------------------------
step "7/8 Configure the new system in chroot"
# -----------------------------------------------------------------------------
ROOT_UUID="$( [[ "$DRY_RUN" == "1" ]] && echo "ROOT-PARTITION-UUID" || blkid -s UUID -o value "$PART_ROOT")"

CHROOT_SCRIPT="$MNT/root/chroot-setup.sh"
write_file "$CHROOT_SCRIPT" <<EOF
#!/usr/bin/env bash
set -Eeuo pipefail

ln -sf /usr/share/zoneinfo/$TIMEZONE /etc/localtime
hwclock --systohc

$(for l in "${LOCALES[@]}"; do echo "sed -i 's/^#\\s*${l}/${l}/' /etc/locale.gen"; done)
locale-gen
echo "LANG=$LANG_DEFAULT" > /etc/locale.conf
echo "KEYMAP=$KEYMAP" > /etc/vconsole.conf

echo "$HOSTNAME_NEW" > /etc/hostname
cat > /etc/hosts <<HOSTS
127.0.0.1   localhost
::1         localhost
127.0.1.1   $HOSTNAME_NEW.localdomain $HOSTNAME_NEW
HOSTS

sed -i 's/^#Color/Color/; s/^#ParallelDownloads.*/ParallelDownloads = 5/' /etc/pacman.conf

useradd -m -G wheel -s /bin/zsh "$USERNAME"
echo '%wheel ALL=(ALL:ALL) ALL' > /etc/sudoers.d/10-wheel
chmod 440 /etc/sudoers.d/10-wheel
passwd -l root

sed -i 's/^HOOKS=.*/HOOKS=(base systemd autodetect microcode modconf kms keyboard sd-vconsole block sd-encrypt filesystems fsck)/' /etc/mkinitcpio.conf
mkinitcpio -P

# GRUB
sed -i 's|^GRUB_CMDLINE_LINUX=.*|GRUB_CMDLINE_LINUX="rd.luks.name=$ROOT_UUID=cryptroot rd.luks.options=discard root=/dev/mapper/cryptroot rootflags=subvol=@"|' /etc/default/grub
sed -i 's|^GRUB_CMDLINE_LINUX_DEFAULT=.*|GRUB_CMDLINE_LINUX_DEFAULT="loglevel=3 quiet splash"|' /etc/default/grub
sed -i 's|^GRUB_TIMEOUT=.*|GRUB_TIMEOUT=3|' /etc/default/grub
grub-install --target=x86_64-efi --efi-directory=/boot --bootloader-id=GRUB $GRUB_NVRAM_OPTION
grub-install --target=x86_64-efi --efi-directory=/boot --removable --no-nvram
grub-mkconfig -o /boot/grub/grub.cfg

cat > /etc/systemd/zram-generator.conf <<ZRAM
[zram0]
zram-size = min(ram / 2, 8192)
compression-algorithm = zstd
ZRAM

umount /.snapshots
rmdir /.snapshots
snapper --no-dbus -c root create-config /
btrfs subvolume delete /.snapshots
mkdir /.snapshots
mount /.snapshots
chmod 750 /.snapshots
snapper --no-dbus -c root set-config \
    TIMELINE_CREATE=yes TIMELINE_LIMIT_HOURLY=3 TIMELINE_LIMIT_DAILY=3 \
    TIMELINE_LIMIT_WEEKLY=2 TIMELINE_LIMIT_MONTHLY=0 TIMELINE_LIMIT_YEARLY=0 \
    NUMBER_LIMIT=8 NUMBER_LIMIT_IMPORTANT=5 ALLOW_GROUPS=wheel
snapper --no-dbus -c root create -d "Fresh installation before post-install"

printf "%s\n" "PACCACHE_ARGS=-k2" > /etc/conf.d/pacman-contrib
install -d -m 0755 /etc/systemd/system/paccache.timer.d
# Clear the vendor's Monday schedule before adding Tuesday.
printf '%s\n' '[Timer]' 'OnCalendar=' 'OnCalendar=Tue *-*-* 00:00:00' > /etc/systemd/system/paccache.timer.d/90-tuesday.conf
systemctl enable NetworkManager systemd-timesyncd fstrim.timer \
    paccache.timer snapper-timeline.timer snapper-cleanup.timer grub-btrfsd

rm -f /root/chroot-setup.sh
EOF

run chmod +x "$CHROOT_SCRIPT"
run arch-chroot "$MNT" /root/chroot-setup.sh

if [[ "$DRY_RUN" == "1" ]]; then
    info "[dry-run] set password for $USERNAME"
else
    printf '%s:%s\n' "$USERNAME" "$USER_PASS" | arch-chroot "$MNT" chpasswd
fi
unset USER_PASS LUKS_PASS
ok "Base system configured"

# -----------------------------------------------------------------------------
step "8/8 Copy the repository into the new installation"
# -----------------------------------------------------------------------------
run cp -a "$REPO_DIR" "$MNT/home/$USERNAME/arch-setup"
run chmod +x "$MNT/home/$USERNAME/arch-setup"/*.sh "$MNT/home/$USERNAME/arch-setup"/scripts/*.sh
run arch-chroot "$MNT" chown -R "$USERNAME:$USERNAME" "/home/$USERNAME/arch-setup"
run cp /tmp/arch-setup-install.log "$MNT/home/$USERNAME/arch-setup/install.log" || true

cat <<EOF

${C_GREEN}${C_BOLD}Stage 1 complete${C_RESET}

Next steps
  1. Run: umount -R /mnt && reboot. Remove installation media when the display turns off.
  2. Enter the disk encryption passphrase.
  3. Sign in as $USERNAME
  4. Connect with nmtui. Select "Activate a connection".
  5. Run: cd ~/arch-setup && bash post-install.sh

EOF
