#!/usr/bin/env bash
# =============================================================================
#
#
# =============================================================================
set -Eeuo pipefail
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../lib/common.sh
source "$REPO_DIR/lib/common.sh"
for arg in "$@"; do [[ "$arg" == "--dry-run" ]] && DRY_RUN=1; done
export DRY_RUN
SYS="$REPO_DIR/system"

[[ $EUID -ne 0 ]] || die "Run as a regular user: bash scripts/harden.sh"
[[ $DRY_RUN == 1 ]] || sudo -v

put() {
    run sudo install -D -m "${3:-644}" "$SYS/$1" "$2"
}
pkg() { local p; for p in "$@"; do pacman -Qq "$p" >/dev/null 2>&1 || run sudo pacman -S --needed --noconfirm "$p"; done; }

# -----------------------------------------------------------------------------
step "1/8: Kernel hardening"
# -----------------------------------------------------------------------------
put sysctl.d/99-hardening.conf /etc/sysctl.d/99-hardening.conf
run sudo sysctl --system -q

if [[ -x /etc/initcpio/post/90-arch-lts-uki ]]; then
    info 'Keeping the signed UKI command line. Review /etc/secure-boot-arch/cmdline for boot parameters.'
elif [[ -f /etc/default/grub ]] && command -v grub-mkconfig >/dev/null; then
    KPARAMS="slab_nomerge init_on_alloc=1 init_on_free=1 page_alloc.shuffle=1 randomize_kstack_offset=on vsyscall=none debugfs=off lsm=landlock,lockdown,yama,integrity,apparmor,bpf"
    current="$(grep -oP '^GRUB_CMDLINE_LINUX_DEFAULT="\K[^"]*' /etc/default/grub || true)"
    new="$current"
    for p in $KPARAMS; do
        key="${p%%=*}"
        new="$(sed -E "s/(^| )${key}(=[^ ]*)?( |$)/ /g" <<<"$new" | xargs)"
        new="$new $p"
    done
    new="$(xargs <<<"$new")"
    if [[ "$new" != "$current" ]]; then
        run sudo sed -i "s|^GRUB_CMDLINE_LINUX_DEFAULT=.*|GRUB_CMDLINE_LINUX_DEFAULT=\"$new\"|" /etc/default/grub
        run sudo grub-mkconfig -o /boot/grub/grub.cfg
        ok "Kernel options take effect after reboot."
    fi
fi

# -----------------------------------------------------------------------------
step "2/8: AppArmor"
# -----------------------------------------------------------------------------
pkg apparmor
run sudo systemctl enable apparmor.service
ok "Verify AppArmor after reboot with sudo aa-status."

# -----------------------------------------------------------------------------
step "3/8: Restrict unused kernel modules"
# -----------------------------------------------------------------------------
put modprobe.d/hardening.conf /etc/modprobe.d/hardening.conf

# -----------------------------------------------------------------------------
step "4/8: Network and DNS"
# -----------------------------------------------------------------------------
pkg ufw
run sudo ufw default deny incoming
run sudo ufw default allow outgoing
run sudo ufw default deny routed
run sudo ufw logging low
run sudo ufw --force enable
run sudo systemctl enable ufw.service

put NetworkManager/conf.d/00-privacy.conf /etc/NetworkManager/conf.d/00-privacy.conf

put resolved.conf.d/10-dns-over-tls.conf /etc/systemd/resolved.conf.d/10-dns-over-tls.conf
run sudo systemctl enable systemd-resolved.service
run sudo ln -sf ../run/systemd/resolve/stub-resolv.conf /etc/resolv.conf

put docker/daemon.json /etc/docker/daemon.json
command -v mariadb >/dev/null && put my.cnf.d/99-local-only.cnf /etc/my.cnf.d/99-local-only.cnf
put ssh/sshd_config.d/10-hardening.conf /etc/ssh/sshd_config.d/10-hardening.conf
run_sh "systemctl is-enabled sshd >/dev/null 2>&1 && warn 'SSH is enabled. If unused, run: sudo systemctl disable --now sshd' || true"

# -----------------------------------------------------------------------------
step "5/8: Local accounts"
# -----------------------------------------------------------------------------
put security/faillock.conf /etc/security/faillock.conf
run sudo visudo -cqf "$SYS/sudoers.d/00-hardening" || die "Invalid sudoers syntax. Configuration was not installed."
put sudoers.d/00-hardening /etc/sudoers.d/00-hardening 440
for f in /etc/pam.d/su /etc/pam.d/su-l; do
    [[ -f "$f" ]] && run sudo sed -i -E 's/^#\s*(auth\s+required\s+pam_wheel\.so\s+use_uid)/\1/' "$f"
done
run chmod 700 "$HOME"

# -----------------------------------------------------------------------------
step "6/8: Screen locking"
# -----------------------------------------------------------------------------
put dms/cli-policy.json /etc/dms/cli-policy.json
run_sh "sudo mkdir -p /etc/systemd/logind.conf.d && printf '[Login]\nHandleLidSwitch=suspend\nHandleLidSwitchExternalPower=suspend\n' | sudo tee /etc/systemd/logind.conf.d/10-lid.conf >/dev/null"

# -----------------------------------------------------------------------------
step "7/8: Disable core dumps"
# -----------------------------------------------------------------------------
put coredump.conf.d/disable.conf /etc/systemd/coredump.conf.d/disable.conf
run_sh "echo '* hard core 0' | sudo tee /etc/security/limits.d/10-nocore.conf >/dev/null"

# -----------------------------------------------------------------------------
step "8/8: Audit tools"
# -----------------------------------------------------------------------------
pkg lynis arch-audit

ok "Hardening configured. Reboot to apply boot-time changes."
cat <<'EOF'

  Run a local security check:   security-check
  Public Wi-Fi sign-in troubleshooting:   secure-dns off   (restore encrypted DNS with secure-dns on)
  Check Secure Boot and UKI status:   bash ~/arch-setup/scripts/secure-boot.sh

EOF
