#!/usr/bin/env bash
# =============================================================================
# post-install.sh — GIAI ĐOẠN 2: cài phần mềm, giao diện, dotfiles
#
# Chạy bằng USER THƯỜNG (không phải root), sau khi đã khởi động vào Arch:
#     cd ~/arch-setup
#     bash post-install.sh            # hỏi từng nhóm phần mềm
#     bash post-install.sh --all      # cài tất cả, không hỏi
#     bash post-install.sh --dry-run  # chỉ in ra những gì sẽ làm
#
# Chạy lại nhiều lần được: thứ gì đã cài/đã cấu hình sẽ được bỏ qua.
# =============================================================================
set -Eeuo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$REPO_DIR/lib/common.sh"
# shellcheck source=lib/hardware.sh
source "$REPO_DIR/lib/hardware.sh"

ASSUME_YES=0
for arg in "$@"; do
    case "$arg" in
        --all) ASSUME_YES=1 ;;
        --dry-run) DRY_RUN=1 ;;
        -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
        *) die "Tham số không hợp lệ: $arg" ;;
    esac
done
export DRY_RUN ASSUME_YES

LOG="$REPO_DIR/post-install.log"
trap 'err "Lỗi ở dòng $LINENO: $BASH_COMMAND"; err "Xem log: $LOG — sửa xong chạy lại script là được."' ERR
start_logging "$LOG"

PKG_DIR="$REPO_DIR/packages"
MISSING=()        # gói không cài được (báo ở cuối)

# =============================================================================
# Hàm cài gói thông minh:
#   - Gói có trong kho chính thức → pacman
#   - Không có → thử AUR (paru)
#   - Gói nào lỗi thì ghi lại, KHÔNG làm dừng cả script
# =============================================================================
install_pkgs() {
    local official=() aur=() p
    for p in "$@"; do
        if pacman -Qq "$p" >/dev/null 2>&1; then continue; fi       # đã cài
        if pacman -Si "$p" >/dev/null 2>&1; then official+=("$p"); else aur+=("$p"); fi
    done

    if (( ${#official[@]} )); then
        info "Kho chính thức: ${official[*]}"
        if ! run sudo pacman -S --needed --noconfirm "${official[@]}"; then
            warn "Cài cả nhóm lỗi → thử từng gói một"
            for p in "${official[@]}"; do
                run sudo pacman -S --needed --noconfirm "$p" || MISSING+=("$p")
            done
        fi
    fi
    if (( ${#aur[@]} )); then
        info "AUR: ${aur[*]}"
        for p in "${aur[@]}"; do
            run paru -S --needed --noconfirm --skipreview "$p" || MISSING+=("$p (AUR)")
        done
    fi
}

install_list() {   # install_list tên_file.txt
    local pkgs; mapfile -t pkgs < <(read_pkg_list "$PKG_DIR/$1")
    install_pkgs "${pkgs[@]}"
}

# Bật service nếu chưa bật
enable_service() { run sudo systemctl enable "$@" || warn "Không bật được: $*"; }

# =============================================================================
step "0. Kiểm tra"
# =============================================================================
[[ $EUID -ne 0 ]] || die "Đừng chạy bằng root/sudo. Chạy: bash post-install.sh"
command -v pacman >/dev/null || die "Script này chỉ chạy trên Arch Linux."
has_internet || die "Chưa có mạng. Chạy 'nmtui' để kết nối Wi-Fi."
hardware_summary
vendor_hints

info "Nhập mật khẩu sudo một lần (script sẽ giữ quyền đến khi xong):"
sudo -v
( while true; do sudo -n true; sleep 50; kill -0 "$$" 2>/dev/null || exit; done ) 2>/dev/null &

# Hỏi trước tất cả lựa chọn → sau đó để máy tự chạy, không phải ngồi canh
echo
info "Chọn các nhóm phần mềm (Enter = Có):"
WANT_KDE=0; WANT_LANGS=0; WANT_DEV=0; WANT_DB=0; WANT_NETSEC=0; WANT_OFFICE=0; WANT_ZALO_AUR=0
ask_yn "  KDE Plasma (session dự phòng, ~2–3 GB)?"            && WANT_KDE=1
ask_yn "  Ngôn ngữ lập trình (C/C++, Python, JS, Java, C#, PHP, Go, Rust...)?" && WANT_LANGS=1
ask_yn "  Công cụ dev (VS Code, Postman, Docker, GitHub CLI)?" && WANT_DEV=1
ask_yn "  Cơ sở dữ liệu (MariaDB, PostgreSQL, SQLite, Valkey, DBeaver)?" && WANT_DB=1
ask_yn "  Mạng & bảo mật + máy ảo (nmap, Wireshark, QEMU/virt-manager)?" && WANT_NETSEC=1
ask_yn "  Văn phòng (WPS, ONLYOFFICE, font MS, Obsidian, công cụ PDF)?" && WANT_OFFICE=1
WANT_HARDEN=0
ask_yn "  Gia cố bảo mật (kernel, AppArmor, DNS mã hóa, tự khóa màn hình...)? [khuyên dùng]" && WANT_HARDEN=1
ask_yn "  Zalo bản cộng đồng trên AUR (không chính thức)? (Không = dùng Zalo Web)" N && WANT_ZALO_AUR=1

GIT_NAME="$(git config --global user.name 2>/dev/null || true)"
GIT_EMAIL="$(git config --global user.email 2>/dev/null || true)"
[[ -n "$GIT_NAME"  ]] || GIT_NAME="$(ask_text "Tên hiển thị cho Git (vd: Ngo Gia Bao)" "")"
[[ -n "$GIT_EMAIL" ]] || GIT_EMAIL="$(ask_text "Email GitHub" "")"

# =============================================================================
step "1. Cấu hình pacman + cài paru (trình cài gói AUR)"
# =============================================================================
run sudo sed -i 's/^#Color/Color/; s/^#ParallelDownloads.*/ParallelDownloads = 5/; s/^#VerbosePkgLists/VerbosePkgLists/' /etc/pacman.conf
run sudo pacman -Syu --noconfirm

if ! command -v paru >/dev/null; then
    run sudo pacman -S --needed --noconfirm base-devel git
    tmpd="$(mktemp -d)"
    run git clone --depth 1 https://aur.archlinux.org/paru-bin.git "$tmpd/paru-bin"
    run_sh "cd '$tmpd/paru-bin' && makepkg -si --noconfirm"
    rm -rf "$tmpd"
fi
ok "paru đã sẵn sàng"

# =============================================================================
step "2. Driver & phần cứng"
# =============================================================================
mapfile -t HW_PKGS < <(detect_hardware_packages)
install_pkgs "${HW_PKGS[@]}"

# =============================================================================
step "3. Nền tảng + giao diện Hyprland"
# =============================================================================
install_list core.txt
install_list desktop.txt
install_pkgs libnotify jq

# ---- DMS (Dux Modular Shell / DankMaterialShell) ----
# Dự án vừa đổi tên → thử lần lượt các tên gói, ưu tiên bản ổn định
if ! command -v dms >/dev/null; then
    DMS_PKG=""
    for cand in dux-shell-bin dux-shell dms-shell-bin dms-shell dux-shell-git dms-shell-git; do
        if paru -Si "$cand" >/dev/null 2>&1; then DMS_PKG="$cand"; break; fi
    done
    if [[ -n "$DMS_PKG" ]]; then
        info "Cài DMS từ gói: $DMS_PKG"
        run paru -S --needed --noconfirm --skipreview "$DMS_PKG" || MISSING+=("$DMS_PKG (DMS)")
    else
        MISSING+=("DMS — xem https://github.com/AvengeMedia/DankMaterialShell để cài thủ công")
    fi
fi

# =============================================================================
step "4. Các nhóm phần mềm đã chọn"
# =============================================================================
(( WANT_KDE ))    && install_list kde.txt
(( WANT_LANGS ))  && install_list langs.txt
(( WANT_DEV ))    && install_list dev.txt
(( WANT_DB ))     && install_list db.txt
(( WANT_NETSEC )) && install_list netsec.txt
(( WANT_OFFICE )) && install_list office.txt
(( WANT_ZALO_AUR )) && install_pkgs zalo-for-linux-bin
true

# =============================================================================
step "5. Dịch vụ hệ thống"
# =============================================================================
enable_service sddm.service
enable_service bluetooth.service
enable_service power-profiles-daemon.service
enable_service ufw.service
run sudo ufw default deny incoming
run sudo ufw default allow outgoing
command -v kdeconnectd >/dev/null && { run sudo ufw allow 1714:1764/udp; run sudo ufw allow 1714:1764/tcp; }  # KDE Connect
run sudo ufw --force enable

# Docker & libvirt: chỉ chạy khi được gọi tới (socket activation) → máy nhẹ hơn
if command -v docker >/dev/null; then
    enable_service docker.socket
    run sudo usermod -aG docker "$USER"
fi
if command -v virsh >/dev/null; then
    enable_service libvirtd.socket
    run sudo usermod -aG libvirt "$USER"
    # libvirt dùng nftables cho mạng ảo
    run_sh "grep -q '^firewall_backend' /etc/libvirt/network.conf 2>/dev/null || echo 'firewall_backend = \"nftables\"' | sudo tee -a /etc/libvirt/network.conf >/dev/null"
fi
if command -v wireshark >/dev/null; then
    run sudo usermod -aG wireshark "$USER"     # bắt gói tin không cần sudo
fi

# Database: chuẩn bị sẵn nhưng KHÔNG tự chạy khi bật máy
if command -v mariadb-install-db >/dev/null && [[ ! -d /var/lib/mysql/mysql ]]; then
    run sudo chattr +C /var/lib/mysql || true            # tắt CoW cho DB trên btrfs
    run sudo mariadb-install-db --user=mysql --basedir=/usr --datadir=/var/lib/mysql
fi
if command -v initdb >/dev/null && [[ ! -f /var/lib/postgres/data/PG_VERSION ]]; then
    run sudo chattr +C /var/lib/postgres/data || true
    run sudo -iu postgres initdb -D /var/lib/postgres/data --locale=C.UTF-8 --encoding=UTF8
fi

# Bật/tắt camera không cần mật khẩu (cho phím camera)
write_file /tmp/20-camera <<'EOF'
%wheel ALL=(root) NOPASSWD: /usr/bin/modprobe -r uvcvideo, /usr/bin/modprobe uvcvideo
EOF
run sudo install -m 440 /tmp/20-camera /etc/sudoers.d/20-camera

# Flatpak (dự phòng)
run_sh "flatpak remote-add --if-not-exists --user flathub https://dl.flathub.org/repo/flathub.flatpakrepo || true"

# =============================================================================
step "6. Màn hình khởi động đẹp (Plymouth) + GRUB"
# =============================================================================
install_pkgs plymouth
if ! grep -q 'plymouth' /etc/mkinitcpio.conf; then
    run sudo sed -i 's/^HOOKS=(base systemd /HOOKS=(base systemd plymouth /' /etc/mkinitcpio.conf
fi
run sudo plymouth-set-default-theme bgrt     # logo hãng máy + vòng xoay, ô nhập mật khẩu LUKS đẹp
run sudo sed -i 's/^GRUB_CMDLINE_LINUX_DEFAULT=.*/GRUB_CMDLINE_LINUX_DEFAULT="loglevel=3 quiet splash"/' /etc/default/grub
run sudo mkinitcpio -P
run sudo grub-mkconfig -o /boot/grub/grub.cfg

# =============================================================================
step "7. Dotfiles (cấu hình cá nhân) bằng GNU Stow"
# =============================================================================
# Upload qua Windows/GitHub web làm mất quyền thực thi → cấp lại
run chmod +x "$REPO_DIR"/*.sh "$REPO_DIR"/scripts/*.sh "$REPO_DIR"/dotfiles/bin/dot-local/bin/* "$REPO_DIR"/dotfiles/hypr/dot-config/hypr/scripts/*.sh
run xdg-user-dirs-update
run mkdir -p "$HOME"/{Projects,Datasets,Labs,Pictures/Screenshots,Videos/Recordings,Videos/Replays,.local/bin}

# File cũ (mặc định của hệ thống) bị trùng → chuyển vào thư mục backup
backup_dir="$HOME/.dotfiles-backup/$(date +%Y%m%d-%H%M%S)"
for pkg in "$REPO_DIR"/dotfiles/*/; do
    name="$(basename "$pkg")"
    while IFS= read -r -d '' f; do
        rel="${f#"$pkg"}"
        rel="$(sed -E 's#(^|/)dot-#\1.#g' <<<"$rel")"     # dot-config → .config
        target="$HOME/$rel"
        if [[ -e "$target" && ! -L "$target" ]]; then
            run mkdir -p "$backup_dir/$(dirname "$rel")"
            run mv "$target" "$backup_dir/$rel"
        fi
    done < <(find "$pkg" -type f -print0)
    # --dotfiles: thư mục "dot-config" trong repo → "~/.config" trên máy
    #   (repo không có thư mục ẩn → upload qua web GitHub không bị sót)
    # --no-folding: tạo thư mục thật, chỉ symlink từng file
    # (để DMS ghi file của nó vào ~/.config/hypr/dms mà không lọt vào repo)
    run stow --dotfiles --no-folding -d "$REPO_DIR/dotfiles" -t "$HOME" -R "$name"
done
[[ -d "$backup_dir" ]] && info "File cũ bị thay đã được lưu ở: $backup_dir"
ok "Đã liên kết dotfiles"

# File mẫu: CHÉP (không symlink) vì app sẽ tự ghi đè lên chúng
copy_if_absent() { [[ -e "$2" ]] || { run mkdir -p "$(dirname "$2")"; run cp "$1" "$2"; }; }
for f in "$REPO_DIR"/templates/hypr-dms/*.lua; do
    copy_if_absent "$f" "$HOME/.config/hypr/dms/$(basename "$f")"
done
run sed -i 's/{{TERMINAL_COMMAND}}/ghostty/g' "$HOME/.config/hypr/dms/binds.lua"
copy_if_absent "$REPO_DIR/templates/ghostty-dankcolors" "$HOME/.config/ghostty/themes/dankcolors"
copy_if_absent "$REPO_DIR/templates/fcitx5-profile"     "$HOME/.config/fcitx5/profile"

# GTK: dùng bộ gõ fcitx trên Wayland
for v in gtk-3.0 gtk-4.0; do
    ini="$HOME/.config/$v/settings.ini"
    [[ -f "$ini" ]] || write_file "$ini" <<<"[Settings]"
    run_sh "grep -q '^gtk-im-module' '$ini' || echo 'gtk-im-module=fcitx' >> '$ini'"
done

# Con trỏ chuột & icon cho app GTK
run_sh "gsettings set org.gnome.desktop.interface cursor-theme 'Bibata-Modern-Classic' 2>/dev/null || true"
run_sh "gsettings set org.gnome.desktop.interface icon-theme 'Papirus-Dark' 2>/dev/null || true"
run_sh "gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark' 2>/dev/null || true"

# DMS tự chạy cùng phiên Hyprland (qua systemd)
if [[ ! -f /usr/lib/systemd/user/hyprland-session.target ]]; then
    write_file "$HOME/.config/systemd/user/hyprland-session.target" <<'EOF'
[Unit]
Description=Hyprland Session Target
BindsTo=graphical-session.target
Wants=graphical-session-pre.target
After=graphical-session-pre.target
PropagatesStopTo=graphical-session.target
EOF
fi
run_sh "systemctl --user daemon-reload 2>/dev/null || true"
run_sh "systemctl --user add-wants hyprland-session.target dms.service 2>/dev/null || warn 'Chưa liên kết được dms.service — sau khi vào Hyprland, chạy: dms systemd enable'"

# Trình duyệt mặc định
run_sh "xdg-settings set default-web-browser brave-browser.desktop 2>/dev/null || true"
run_sh "xdg-mime default org.kde.dolphin.desktop inode/directory 2>/dev/null || true"
run_sh "xdg-mime default org.kde.okular.desktop application/pdf 2>/dev/null || true"

# Git
[[ -n "$GIT_NAME"  ]] && run git config --global user.name "$GIT_NAME"
[[ -n "$GIT_EMAIL" ]] && run git config --global user.email "$GIT_EMAIL"
run git config --global init.defaultBranch main
run git config --global pull.rebase false
run git config --global core.editor nvim

# =============================================================================
step "8. Công cụ cho từng ngôn ngữ"
# =============================================================================
if command -v rustup >/dev/null; then run rustup default stable; fi
if command -v uv >/dev/null; then
    while read -r t; do run uv tool install --quiet "$t" || MISSING+=("uv tool: $t"); done < <(read_pkg_list "$PKG_DIR/uv-tools.txt")
fi
if command -v code >/dev/null; then
    while read -r e; do
        run code --install-extension "$e" --force >/dev/null 2>&1 || MISSING+=("VS Code: $e")
    done < <(read_pkg_list "$PKG_DIR/vscode-extensions.txt")
fi
command -v tldr >/dev/null && run_sh "tldr --update >/dev/null 2>&1 || true"

# =============================================================================
step "9. Gia cố bảo mật"
# =============================================================================
if (( WANT_HARDEN )); then
    bash "$REPO_DIR/scripts/harden.sh"     # DRY_RUN được truyền qua biến môi trường
else
    warn "Bỏ qua gia cố bảo mật. Chạy sau bằng: bash ~/arch-setup/scripts/harden.sh"
fi

# =============================================================================
step "10. Snapshot sau khi cài xong"
# =============================================================================
run sudo snapper -c root create -d "Sau post-install (he thong hoan chinh)" || true

# =============================================================================
echo
ok "HOÀN TẤT GIAI ĐOẠN 2!"
# =============================================================================
if (( ${#MISSING[@]} )); then
    warn "Một số mục KHÔNG cài được (thường do đổi tên gói hoặc AUR tạm lỗi):"
    for m in "${MISSING[@]}"; do echo "    - $m"; done
    echo "  → Chạy lại: bash post-install.sh, hoặc gửi danh sách này để được hỗ trợ."
fi
cat <<EOF

Việc tiếp theo:
  1. Khởi động lại:  reboot
  2. Ở màn hình đăng nhập, chọn phiên "Hyprland" (góc màn hình), đăng nhập
  3. Super + /       → xem tất cả phím tắt
     Super + Space   → mở ứng dụng
     Super + ,       → cài đặt DMS (hình nền, theme, màu...)
  4. Kiểm tra bảo mật:  security-check
  5. (Tùy chọn) Máy ảo Kali:  bash ~/arch-setup/scripts/setup-kali-vm.sh
  6. (Nâng cao, sau vài ngày dùng ổn) Secure Boot:  bash ~/arch-setup/scripts/secure-boot.sh
  7. Cập nhật máy mỗi tuần:  update

EOF
