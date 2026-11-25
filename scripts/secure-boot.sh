#!/usr/bin/env bash
# =============================================================================
# secure-boot.sh — Bật SECURE BOOT bằng khóa của riêng bạn (sbctl)
#
# ⚠️  NÂNG CAO. Chỉ làm khi máy đã cài xong và chạy ổn định vài ngày.
#     Chạy:  bash ~/arch-setup/scripts/secure-boot.sh
#
# Secure Boot làm gì? Firmware chỉ chạy bootloader/kernel có CHỮ KÝ của bạn.
# Kẻ có máy trong tay không thể thay GRUB/kernel bằng bản cài mã độc
# (ví dụ để ghi lại mật khẩu mã hóa ổ đĩa khi bạn gõ).
#
# Quy trình (script sẽ hướng dẫn từng bước):
#   1. Vào BIOS → Secure Boot → chuyển sang "Setup Mode" (Reset/Clear keys)
#   2. Chạy script → tạo khóa riêng, nạp khóa vào firmware (kèm khóa Microsoft
#      để card mạng/màn hình của laptop vẫn khởi động được), ký GRUB + kernel
#   3. Vào BIOS → BẬT Secure Boot → đặt MẬT KHẨU BIOS (để không ai tắt được)
#
# Sau này mỗi lần cập nhật kernel/GRUB, sbctl TỰ ĐỘNG ký lại (pacman hook).
# =============================================================================
set -Eeuo pipefail
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../lib/common.sh
source "$REPO_DIR/lib/common.sh"

[[ $EUID -ne 0 ]] || die "Chạy bằng user thường."
[[ -d /sys/firmware/efi ]] || die "Máy không boot UEFI."
sudo -v
pacman -Qq sbctl >/dev/null 2>&1 || sudo pacman -S --needed --noconfirm sbctl

step "Kiểm tra trạng thái Secure Boot"
sudo sbctl status || true

if sudo sbctl status 2>/dev/null | grep -qiE 'Secure Boot:.*Enabled'; then
    ok "Secure Boot đã bật rồi."
    sudo sbctl verify || true
    exit 0
fi

if ! sudo sbctl status 2>/dev/null | grep -qiE 'Setup Mode:.*Enabled'; then
    cat <<'EOF'

Firmware CHƯA ở Setup Mode. Hãy:
  1. Khởi động lại, vào BIOS (thường F2 / Del / F10 / Esc)
  2. Mục Security / Boot → Secure Boot
  3. Chọn "Reset to Setup Mode" hoặc "Clear All Secure Boot Keys"
     (KHÔNG chọn "Restore Factory Keys")
  4. Lưu, khởi động lại vào Arch, rồi chạy lại script này.

Lệnh vào thẳng BIOS:  systemctl reboot --firmware-setup
EOF
    exit 0
fi

warn "Sắp tạo khóa và nạp vào firmware. Nếu không chắc chắn, bấm Ctrl+C để dừng."
ask_yn "Tiếp tục?" N || die "Đã hủy."

step "1/4 Tạo khóa Secure Boot riêng"
[[ -d /var/lib/sbctl/keys ]] || sudo sbctl create-keys

step "2/4 Nạp khóa vào firmware (kèm khóa Microsoft — bắt buộc trên nhiều laptop)"
sudo sbctl enroll-keys --microsoft

step "3/4 Cài lại GRUB ở chế độ tương thích Secure Boot"
sudo grub-install --target=x86_64-efi --efi-directory=/boot --bootloader-id=GRUB --modules="tpm" --disable-shim-lock
sudo grub-install --target=x86_64-efi --efi-directory=/boot --removable --modules="tpm" --disable-shim-lock
sudo grub-mkconfig -o /boot/grub/grub.cfg

step "4/4 Ký bootloader và kernel"
for f in /boot/EFI/GRUB/grubx64.efi /boot/EFI/BOOT/BOOTX64.EFI /boot/vmlinuz-linux /boot/vmlinuz-linux-lts; do
    [[ -f "$f" ]] && sudo sbctl sign -s "$f"
done
sudo sbctl verify

cat <<EOF

${C_GREEN}${C_BOLD}Đã ký xong!${C_RESET} Việc cuối cùng (làm trong BIOS):
  1. systemctl reboot --firmware-setup
  2. BẬT Secure Boot
  3. Đặt MẬT KHẨU BIOS (Supervisor/Administrator password) — để không ai tắt Secure Boot được
  4. Lưu và khởi động lại → kiểm tra bằng: security-check

Lỡ không khởi động được: vào BIOS TẮT Secure Boot là máy chạy lại bình thường.
EOF
