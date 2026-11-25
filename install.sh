#!/usr/bin/env bash
# =============================================================================
# install.sh — GIAI ĐOẠN 1: cài Arch Linux nền tảng từ USB live
#
# Chạy trong môi trường USB Arch (sau khi đã kết nối mạng):
#     bash install.sh --dry-run    # chạy thử: chỉ in ra những gì SẼ làm
#     bash install.sh              # cài thật
#
# Script này sẽ:
#   1. Kiểm tra máy (UEFI, mạng, đồng hồ)
#   2. Hỏi: ổ đĩa, hostname, user, mật khẩu, mật khẩu mã hóa ổ
#   3. XÓA SẠCH ổ đã chọn → tạo EFI + LUKS2 (mã hóa) + btrfs (subvolume)
#   4. Cài hệ thống nền, GRUB, snapper (snapshot), zram, NetworkManager
#   5. Chép repo này vào /home/<user>/arch-setup để chạy post-install.sh
# =============================================================================
set -Eeuo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$REPO_DIR/lib/common.sh"

for arg in "$@"; do
    case "$arg" in
        --dry-run) DRY_RUN=1 ;;
        -h|--help) sed -n '2,16p' "$0"; exit 0 ;;
        *) die "Tham số không hợp lệ: $arg" ;;
    esac
done
export DRY_RUN

trap 'err "Lỗi ở dòng $LINENO: $BASH_COMMAND"; err "Xem log: /tmp/arch-setup-install.log"' ERR
start_logging /tmp/arch-setup-install.log

# Cấu hình mặc định (có thể đổi ở đây nếu muốn)
TIMEZONE="Asia/Ho_Chi_Minh"
KEYMAP="us"
LOCALES=("en_US.UTF-8 UTF-8" "vi_VN.UTF-8 UTF-8")
LANG_DEFAULT="en_US.UTF-8"
EFI_SIZE="1G"
MNT="/mnt"
BTRFS_OPTS="noatime,compress=zstd:1"

# -----------------------------------------------------------------------------
step "1/8 Kiểm tra môi trường"
# -----------------------------------------------------------------------------
[[ $EUID -eq 0 ]] || die "Phải chạy bằng root (trên USB live bạn đã là root)."
[[ -d /sys/firmware/efi/efivars ]] || die "Máy KHÔNG boot ở chế độ UEFI. Vào BIOS bật UEFI, tắt Legacy/CSM rồi boot lại USB."
ok "Máy đang boot ở chế độ UEFI"
has_internet || die "Không có mạng. Kết nối Wi-Fi bằng: iwctl  (gõ: station wlan0 connect TÊN_WIFI)"
ok "Đã có kết nối mạng"
run timedatectl set-ntp true
ok "Đã bật đồng bộ thời gian"

CPU_VENDOR="$(grep -m1 -o -E 'GenuineIntel|AuthenticAMD' /proc/cpuinfo || true)"
case "$CPU_VENDOR" in
    GenuineIntel) UCODE="intel-ucode" ;;
    AuthenticAMD) UCODE="amd-ucode" ;;
    *) UCODE=""; warn "Không nhận diện được CPU, bỏ qua microcode." ;;
esac
[[ -n "$UCODE" ]] && ok "CPU: $CPU_VENDOR → cài $UCODE"

# -----------------------------------------------------------------------------
step "2/8 Chọn ổ đĩa để cài"
# -----------------------------------------------------------------------------
# Ổ chứa USB live (để loại ra, tránh xóa nhầm)
LIVE_DISK=""
if src="$(findmnt -no SOURCE /run/archiso/bootmnt 2>/dev/null)"; then
    LIVE_DISK="/dev/$(lsblk -no PKNAME "$src" 2>/dev/null || true)"
fi

mapfile -t DISKS < <(lsblk -dpno NAME,TYPE,RM | awk '$2=="disk"{print $1}' | grep -v -E '^/dev/(loop|sr|zram)' | grep -v -x -F "${LIVE_DISK:-/nonexistent}" || true)
(( ${#DISKS[@]} > 0 )) || die "Không tìm thấy ổ đĩa nào để cài."

echo "Các ổ đĩa tìm thấy:"
for i in "${!DISKS[@]}"; do
    d="${DISKS[$i]}"
    printf '  %d) %-15s %8s  %s\n' "$((i+1))" "$d" "$(lsblk -dno SIZE "$d")" "$(lsblk -dno MODEL "$d" | xargs)"
done
while true; do
    choice="$(ask_text "Chọn số thứ tự ổ đĩa" "1")"
    if [[ "$choice" =~ ^[0-9]+$ ]] && (( choice >= 1 && choice <= ${#DISKS[@]} )); then
        DISK="${DISKS[$((choice-1))]}"; break
    fi
    echo "Lựa chọn không hợp lệ."
done

# Tên phân vùng: nvme0n1 → nvme0n1p1 ; sda → sda1
if [[ "$DISK" =~ [0-9]$ ]]; then P="${DISK}p"; else P="${DISK}"; fi
PART_EFI="${P}1"
PART_ROOT="${P}2"

# -----------------------------------------------------------------------------
step "3/8 Thông tin hệ thống mới"
# -----------------------------------------------------------------------------
HOSTNAME_NEW="$(ask_text "Tên máy (hostname)" "arch-laptop")"
USERNAME="$(ask_text "Tên đăng nhập (chữ thường, không dấu)" "bao")"
[[ "$USERNAME" =~ ^[a-z_][a-z0-9_-]*$ ]] || die "Tên đăng nhập không hợp lệ: $USERNAME"
echo
info "Mật khẩu user dùng để đăng nhập và chạy sudo."
USER_PASS="$(ask_secret "Mật khẩu cho user $USERNAME")"
echo
info "Mật khẩu MÃ HÓA Ổ ĐĨA (LUKS) — phải nhập mỗi lần bật máy."
warn "QUÊN mật khẩu này = MẤT TOÀN BỘ DỮ LIỆU, không có cách khôi phục. Hãy ghi lại cẩn thận."
LUKS_PASS="$(ask_secret "Mật khẩu mã hóa ổ đĩa")"

# -----------------------------------------------------------------------------
step "4/8 XÁC NHẬN"
# -----------------------------------------------------------------------------
cat <<EOF

  Ổ đĩa      : $DISK  ($(lsblk -dno SIZE "$DISK"), $(lsblk -dno MODEL "$DISK" | xargs))
  Phân vùng  : $PART_EFI (EFI $EFI_SIZE, FAT32)  +  $PART_ROOT (LUKS2 → btrfs)
  Hostname   : $HOSTNAME_NEW
  User       : $USERNAME  (tài khoản root sẽ bị khóa, dùng sudo)
  Múi giờ    : $TIMEZONE
  Chế độ     : $([[ "$DRY_RUN" == "1" ]] && echo "CHẠY THỬ (không thay đổi gì)" || echo "CÀI THẬT")

EOF
warn "TOÀN BỘ DỮ LIỆU trên $DISK sẽ bị XÓA VĨNH VIỄN."
read -r -p "Gõ chính xác YES (in hoa) để tiếp tục: " confirm
[[ "$confirm" == "YES" ]] || die "Đã hủy. Chưa có gì bị thay đổi."

# -----------------------------------------------------------------------------
step "5/8 Chia phân vùng, mã hóa, tạo btrfs"
# -----------------------------------------------------------------------------
# Gỡ mọi thứ còn mount từ lần chạy trước (nếu có)
run_sh "umount -R $MNT 2>/dev/null || true"
run_sh "cryptsetup close cryptroot 2>/dev/null || true"

run wipefs -af "$DISK"
run sgdisk --zap-all "$DISK"
run sgdisk -n1:0:+"$EFI_SIZE" -t1:ef00 -c1:EFI "$DISK"
run sgdisk -n2:0:0 -t2:8309 -c2:cryptroot "$DISK"
run partprobe "$DISK"
run sleep 2
ok "Đã tạo phân vùng"

run mkfs.fat -F32 -n EFI "$PART_EFI"

if [[ "$DRY_RUN" == "1" ]]; then
    info "[dry-run] cryptsetup luksFormat --type luks2 $PART_ROOT  (mật khẩu đọc từ biến, không hiện ra)"
    info "[dry-run] cryptsetup open $PART_ROOT cryptroot"
else
    printf '%s' "$LUKS_PASS" | cryptsetup luksFormat --type luks2 --batch-mode --key-file - "$PART_ROOT"
    printf '%s' "$LUKS_PASS" | cryptsetup open --allow-discards --persistent --key-file - "$PART_ROOT" cryptroot
fi
ok "Đã mã hóa phân vùng hệ thống (LUKS2)"

run mkfs.btrfs -f -L arch /dev/mapper/cryptroot
run mount /dev/mapper/cryptroot "$MNT"
# Subvolume:
#   @           → /                       (hệ thống, được snapshot)
#   @home       → /home                   (dữ liệu cá nhân, KHÔNG rollback theo hệ thống)
#   @snapshots  → /.snapshots             (nơi snapper lưu snapshot)
#   @var_log    → /var/log                (log giữ nguyên khi rollback, để còn debug)
#   @pkg        → /var/cache/pacman/pkg   (cache gói, không cần snapshot)
#   @vms        → /var/lib/libvirt/images (máy ảo: không snapshot, tắt CoW)
#   @docker     → /var/lib/docker         (docker: không snapshot)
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
# Tắt Copy-on-Write cho thư mục máy ảo (file ổ ảo bị ghi liên tục → CoW làm chậm & phân mảnh)
run chattr +C "$MNT/var/lib/libvirt/images"
run mount -o fmask=0077,dmask=0077 "$PART_EFI" "$MNT/boot"
ok "Đã mount toàn bộ subvolume"

# -----------------------------------------------------------------------------
step "6/8 Cài hệ thống nền (pacstrap) — mất vài phút"
# -----------------------------------------------------------------------------
run reflector --country Vietnam,Singapore,Japan --protocol https --latest 15 --sort rate --save /etc/pacman.d/mirrorlist || warn "reflector lỗi, dùng mirror mặc định."
run_sh "sed -i 's/^#ParallelDownloads.*/ParallelDownloads = 5/' /etc/pacman.conf"

mapfile -t BASE_PKGS < <(read_pkg_list "$REPO_DIR/packages/base.txt")
[[ -n "$UCODE" ]] && BASE_PKGS+=("$UCODE")
run pacstrap -K "$MNT" "${BASE_PKGS[@]}"
ok "Đã cài ${#BASE_PKGS[@]} gói nền"

# fstab: bỏ subvolid= để rollback snapshot hoạt động đúng
run_sh "genfstab -U $MNT | sed -E 's/,subvolid=[0-9]+//; s/subvolid=[0-9]+,//' >> $MNT/etc/fstab"
ok "Đã tạo /etc/fstab"

# -----------------------------------------------------------------------------
step "7/8 Cấu hình hệ thống mới (trong chroot)"
# -----------------------------------------------------------------------------
ROOT_UUID="$( [[ "$DRY_RUN" == "1" ]] && echo "UUID-CUA-PHAN-VUNG" || blkid -s UUID -o value "$PART_ROOT")"

# Ghi script cấu hình rồi chạy nó bên trong hệ thống mới
CHROOT_SCRIPT="$MNT/root/chroot-setup.sh"
write_file "$CHROOT_SCRIPT" <<EOF
#!/usr/bin/env bash
set -Eeuo pipefail

# Múi giờ & đồng hồ
ln -sf /usr/share/zoneinfo/$TIMEZONE /etc/localtime
hwclock --systohc

# Ngôn ngữ hệ thống
$(for l in "${LOCALES[@]}"; do echo "sed -i 's/^#\\s*${l}/${l}/' /etc/locale.gen"; done)
locale-gen
echo "LANG=$LANG_DEFAULT" > /etc/locale.conf
echo "KEYMAP=$KEYMAP" > /etc/vconsole.conf

# Tên máy
echo "$HOSTNAME_NEW" > /etc/hostname
cat > /etc/hosts <<HOSTS
127.0.0.1   localhost
::1         localhost
127.0.1.1   $HOSTNAME_NEW.localdomain $HOSTNAME_NEW
HOSTS

# Pacman: màu sắc + tải song song
sed -i 's/^#Color/Color/; s/^#ParallelDownloads.*/ParallelDownloads = 5/' /etc/pacman.conf

# User + sudo (root bị khóa — an toàn hơn)
useradd -m -G wheel -s /bin/zsh "$USERNAME"
echo '%wheel ALL=(ALL:ALL) ALL' > /etc/sudoers.d/10-wheel
chmod 440 /etc/sudoers.d/10-wheel
passwd -l root

# initramfs: dùng systemd + sd-encrypt để mở ổ LUKS khi khởi động
sed -i 's/^HOOKS=.*/HOOKS=(base systemd autodetect microcode modconf kms keyboard sd-vconsole block sd-encrypt filesystems fsck)/' /etc/mkinitcpio.conf
mkinitcpio -P

# GRUB
sed -i 's|^GRUB_CMDLINE_LINUX=.*|GRUB_CMDLINE_LINUX="rd.luks.name=$ROOT_UUID=cryptroot rd.luks.options=discard root=/dev/mapper/cryptroot rootflags=subvol=@"|' /etc/default/grub
sed -i 's|^GRUB_CMDLINE_LINUX_DEFAULT=.*|GRUB_CMDLINE_LINUX_DEFAULT="loglevel=3 quiet"|' /etc/default/grub
sed -i 's|^GRUB_TIMEOUT=.*|GRUB_TIMEOUT=3|' /etc/default/grub
grub-install --target=x86_64-efi --efi-directory=/boot --bootloader-id=GRUB
# Bản dự phòng ở đường dẫn chuẩn — giúp boot được cả trên máy "khó tính" với UEFI
grub-install --target=x86_64-efi --efi-directory=/boot --removable
grub-mkconfig -o /boot/grub/grub.cfg

# zram: swap nén trong RAM (nhanh, không cần phân vùng swap)
cat > /etc/systemd/zram-generator.conf <<ZRAM
[zram0]
zram-size = min(ram / 2, 8192)
compression-algorithm = zstd
ZRAM

# Snapper: snapshot cho hệ thống (/)
umount /.snapshots
rmdir /.snapshots
snapper --no-dbus -c root create-config /
btrfs subvolume delete /.snapshots
mkdir /.snapshots
mount /.snapshots
chmod 750 /.snapshots
snapper --no-dbus -c root set-config \
    TIMELINE_CREATE=yes TIMELINE_LIMIT_HOURLY=3 TIMELINE_LIMIT_DAILY=5 \
    TIMELINE_LIMIT_WEEKLY=2 TIMELINE_LIMIT_MONTHLY=0 TIMELINE_LIMIT_YEARLY=0 \
    NUMBER_LIMIT=10 NUMBER_LIMIT_IMPORTANT=5 ALLOW_GROUPS=wheel
snapper --no-dbus -c root create -d "Cai dat moi (truoc post-install)"

# Dịch vụ chạy khi khởi động
systemctl enable NetworkManager systemd-timesyncd fstrim.timer \
    snapper-timeline.timer snapper-cleanup.timer grub-btrfsd

rm -f /root/chroot-setup.sh
EOF

run chmod +x "$CHROOT_SCRIPT"
run arch-chroot "$MNT" /root/chroot-setup.sh

# Đặt mật khẩu user (truyền qua stdin, không lưu vào file)
if [[ "$DRY_RUN" == "1" ]]; then
    info "[dry-run] đặt mật khẩu cho $USERNAME"
else
    printf '%s:%s\n' "$USERNAME" "$USER_PASS" | arch-chroot "$MNT" chpasswd
fi
unset USER_PASS LUKS_PASS
ok "Đã cấu hình hệ thống"

# -----------------------------------------------------------------------------
step "8/8 Chép repo vào máy mới"
# -----------------------------------------------------------------------------
run cp -a "$REPO_DIR" "$MNT/home/$USERNAME/arch-setup"
run chmod +x "$MNT/home/$USERNAME/arch-setup"/*.sh "$MNT/home/$USERNAME/arch-setup"/scripts/*.sh
run arch-chroot "$MNT" chown -R "$USERNAME:$USERNAME" "/home/$USERNAME/arch-setup"
run cp /tmp/arch-setup-install.log "$MNT/home/$USERNAME/arch-setup/install.log" || true

cat <<EOF

${C_GREEN}${C_BOLD}HOÀN TẤT GIAI ĐOẠN 1!${C_RESET}

Việc tiếp theo:
  1. Gõ:  umount -R /mnt && reboot   (rút USB khi máy tắt màn hình)
  2. Nhập mật khẩu MÃ HÓA Ổ ĐĨA khi được hỏi
  3. Đăng nhập bằng user: $USERNAME
  4. Kết nối mạng:  nmtui   (chọn "Activate a connection")
  5. Chạy:  cd ~/arch-setup && bash post-install.sh

EOF
