#!/usr/bin/env bash
# =============================================================================
# harden.sh — GIA CỐ BẢO MẬT hệ điều hành
#
# post-install.sh tự gọi script này. Chạy riêng (an toàn khi chạy lại nhiều lần):
#     bash ~/arch-setup/scripts/harden.sh            # áp dụng
#     bash ~/arch-setup/scripts/harden.sh --dry-run  # xem trước
#
# Các lớp bảo vệ (file cấu hình nằm trong ~/arch-setup/system/):
#   1. Kernel: sysctl + tham số khởi động (che địa chỉ bộ nhớ, xóa RAM khi giải phóng...)
#   2. AppArmor: giới hạn quyền từng chương trình
#   3. Chặn module kernel cũ/hiếm dùng, chặn FireWire (đọc trộm RAM)
#   4. Mạng: firewall, MAC ngẫu nhiên, DNS mã hóa, dịch vụ chỉ nghe ở localhost
#   5. Tài khoản: khóa khi nhập sai mật khẩu, sudo chặt hơn, su chỉ cho nhóm wheel
#   6. Tự khóa màn hình (10 phút cắm sạc / 5 phút dùng pin / khi gập máy)
#   7. Không lưu core dump (tránh lộ mật khẩu còn trong RAM)
#   8. Công cụ kiểm tra: lynis, arch-audit → lệnh "security-check"
# =============================================================================
set -Eeuo pipefail
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../lib/common.sh
source "$REPO_DIR/lib/common.sh"
for arg in "$@"; do [[ "$arg" == "--dry-run" ]] && DRY_RUN=1; done
export DRY_RUN
SYS="$REPO_DIR/system"

[[ $EUID -ne 0 ]] || die "Chạy bằng user thường: bash scripts/harden.sh"
sudo -v

# Cài file cấu hình hệ thống (luôn ghi đè bằng bản trong repo)
put() {  # put <file trong system/> <đích> [quyền]
    run sudo install -D -m "${3:-644}" "$SYS/$1" "$2"
}
pkg() { local p; for p in "$@"; do pacman -Qq "$p" >/dev/null 2>&1 || run sudo pacman -S --needed --noconfirm "$p"; done; }

# -----------------------------------------------------------------------------
step "Bảo mật 1/8: Kernel"
# -----------------------------------------------------------------------------
put sysctl.d/99-hardening.conf /etc/sysctl.d/99-hardening.conf
run sudo sysctl --system -q

# Tham số khởi động kernel:
#   slab_nomerge, init_on_alloc/free → khó khai thác lỗi bộ nhớ; RAM được xóa khi giải phóng
#   page_alloc.shuffle, randomize_kstack_offset → ngẫu nhiên hóa bộ nhớ (khó đoán địa chỉ)
#   vsyscall=none, debugfs=off → bỏ các giao diện cũ/hay bị lợi dụng
#   lsm=... → bật AppArmor cùng các module bảo mật khác
KPARAMS="slab_nomerge init_on_alloc=1 init_on_free=1 page_alloc.shuffle=1 randomize_kstack_offset=on vsyscall=none debugfs=off lsm=landlock,lockdown,yama,integrity,apparmor,bpf"
current="$(grep -oP '^GRUB_CMDLINE_LINUX_DEFAULT="\K[^"]*' /etc/default/grub || true)"
new="$current"
for p in $KPARAMS; do
    key="${p%%=*}"
    # bỏ giá trị cũ của cùng tham số rồi thêm giá trị mới
    new="$(sed -E "s/(^| )${key}(=[^ ]*)?( |$)/ /g" <<<"$new" | xargs)"
    new="$new $p"
done
new="$(xargs <<<"$new")"
if [[ "$new" != "$current" ]]; then
    run sudo sed -i "s|^GRUB_CMDLINE_LINUX_DEFAULT=.*|GRUB_CMDLINE_LINUX_DEFAULT=\"$new\"|" /etc/default/grub
    run sudo grub-mkconfig -o /boot/grub/grub.cfg
    ok "Đã thêm tham số bảo mật kernel (có hiệu lực sau khi khởi động lại)"
fi

# -----------------------------------------------------------------------------
step "Bảo mật 2/8: AppArmor"
# -----------------------------------------------------------------------------
pkg apparmor
run sudo systemctl enable apparmor.service
ok "AppArmor sẽ chạy từ lần khởi động sau (kiểm tra: sudo aa-status)"

# -----------------------------------------------------------------------------
step "Bảo mật 3/8: Chặn module kernel nguy hiểm"
# -----------------------------------------------------------------------------
put modprobe.d/hardening.conf /etc/modprobe.d/hardening.conf

# -----------------------------------------------------------------------------
step "Bảo mật 4/8: Mạng"
# -----------------------------------------------------------------------------
pkg ufw
run sudo ufw default deny incoming
run sudo ufw default allow outgoing
run sudo ufw default deny routed
# Docker/máy ảo cần chuyển tiếp gói tin qua cầu mạng ảo của chúng
# - virbr0  (mạng NAT "default"): máy ảo dùng DHCP/DNS của máy chủ và ra Internet
# - virbr-lab (mạng lab cách ly): CHỈ cho DHCP/DNS, máy mục tiêu không chạm được vào máy thật
run_sh "sudo ufw allow in on virbr0 >/dev/null; sudo ufw route allow in on virbr0 >/dev/null"
run_sh "sudo ufw allow in on virbr-lab to any port 67 proto udp >/dev/null; sudo ufw allow in on virbr-lab to any port 53 >/dev/null"
run_sh "sudo ufw allow in on docker0 >/dev/null; sudo ufw route allow in on docker0 >/dev/null"
run sudo ufw logging low
run sudo ufw --force enable
run sudo systemctl enable ufw.service

# MAC ngẫu nhiên + IPv6 riêng tư
put NetworkManager/conf.d/00-privacy.conf /etc/NetworkManager/conf.d/00-privacy.conf

# DNS mã hóa qua systemd-resolved
put resolved.conf.d/10-dns-over-tls.conf /etc/systemd/resolved.conf.d/10-dns-over-tls.conf
run sudo systemctl enable systemd-resolved.service
run sudo ln -sf ../run/systemd/resolve/stub-resolv.conf /etc/resolv.conf

# Dịch vụ dev chỉ nghe ở localhost (Docker -p 3000:3000 mặc định mở ra cả mạng
# và VƯỢT QUA ufw — đây là lỗi bảo mật rất hay gặp)
put docker/daemon.json /etc/docker/daemon.json
command -v mariadb >/dev/null && put my.cnf.d/99-local-only.cnf /etc/my.cnf.d/99-local-only.cnf
# SSH server đang TẮT; nếu sau này bật thì cấu hình an toàn đã có sẵn
put ssh/sshd_config.d/10-hardening.conf /etc/ssh/sshd_config.d/10-hardening.conf
run_sh "systemctl is-enabled sshd >/dev/null 2>&1 && warn 'SSH server đang bật — nếu không dùng: sudo systemctl disable --now sshd' || true"

# -----------------------------------------------------------------------------
step "Bảo mật 5/8: Tài khoản"
# -----------------------------------------------------------------------------
put security/faillock.conf /etc/security/faillock.conf
# Kiểm tra cú pháp TRƯỚC khi cài (file sudoers lỗi = mất quyền sudo)
run sudo visudo -cqf "$SYS/sudoers.d/00-hardening" || die "File sudoers lỗi cú pháp — không cài."
put sudoers.d/00-hardening /etc/sudoers.d/00-hardening 440
# Chỉ nhóm wheel mới dùng được lệnh su
for f in /etc/pam.d/su /etc/pam.d/su-l; do
    [[ -f "$f" ]] && run sudo sed -i -E 's/^#\s*(auth\s+required\s+pam_wheel\.so\s+use_uid)/\1/' "$f"
done
# Thư mục home chỉ chủ nhân đọc được
run chmod 700 "$HOME"

# -----------------------------------------------------------------------------
step "Bảo mật 6/8: Tự khóa màn hình"
# -----------------------------------------------------------------------------
# Chính sách quản trị của DMS: khóa sau 10 phút (cắm sạc) / 5 phút (pin),
# khóa trước khi ngủ/gập máy, và CHẶN mở khóa bằng lệnh (malware không mở được).
# Muốn đổi thời gian: sửa ~/arch-setup/system/dms/cli-policy.json rồi chạy lại script này.
put dms/cli-policy.json /etc/dms/cli-policy.json
# Gập máy → ngủ (DMS khóa màn hình trước khi ngủ)
run_sh "sudo mkdir -p /etc/systemd/logind.conf.d && printf '[Login]\nHandleLidSwitch=suspend\nHandleLidSwitchExternalPower=suspend\n' | sudo tee /etc/systemd/logind.conf.d/10-lid.conf >/dev/null"

# -----------------------------------------------------------------------------
step "Bảo mật 7/8: Không lưu core dump"
# -----------------------------------------------------------------------------
put coredump.conf.d/disable.conf /etc/systemd/coredump.conf.d/disable.conf
run_sh "echo '* hard core 0' | sudo tee /etc/security/limits.d/10-nocore.conf >/dev/null"

# -----------------------------------------------------------------------------
step "Bảo mật 8/8: Công cụ kiểm tra"
# -----------------------------------------------------------------------------
pkg lynis arch-audit

ok "Đã gia cố bảo mật. KHỞI ĐỘNG LẠI để mọi thứ có hiệu lực."
cat <<'EOF'

  Kiểm tra bảo mật bất cứ lúc nào:   security-check
  Wi-Fi công cộng không hiện trang đăng nhập:   secure-dns off   (xong thì: secure-dns on)
  Bật Secure Boot (nâng cao, làm sau khi máy đã chạy ổn):   bash ~/arch-setup/scripts/secure-boot.sh

EOF
