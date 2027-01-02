#!/usr/bin/env bash
# =============================================================================
#
#     cd ~/arch-setup
#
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
        -h|--help) printf '%s\n' 'Usage: bash post-install.sh [--all] [--dry-run]'; exit 0 ;;
        *) die "Unknown option: $arg" ;;
    esac
done
export DRY_RUN ASSUME_YES

LOG="$REPO_DIR/post-install.log"
trap 'err "Error on line $LINENO: $BASH_COMMAND"; err "See $LOG before retrying."' ERR
start_logging "$LOG"

PKG_DIR="$REPO_DIR/packages"
MISSING=()

# =============================================================================
# =============================================================================
install_pkgs() {
    local official=() aur=() p
    for p in "$@"; do
        if pacman -Qq "$p" >/dev/null 2>&1; then continue; fi
        if pacman -Si "$p" >/dev/null 2>&1; then official+=("$p"); else aur+=("$p"); fi
    done

    if (( ${#official[@]} )); then
        info "Official repositories: ${official[*]}"
        if ! run sudo pacman -S --needed --noconfirm "${official[@]}"; then
            warn "Batch install failed. Retrying individual packages."
            for p in "${official[@]}"; do
                run sudo pacman -S --needed --noconfirm "$p" || MISSING+=("$p")
            done
        fi
    fi
    if (( ${#aur[@]} )); then
        info "AUR: ${aur[*]}"
        for p in "${aur[@]}"; do
            run paru -S --needed "$p" || MISSING+=("$p (AUR)")
        done
    fi
}

install_list() {
    local pkgs; mapfile -t pkgs < <(read_pkg_list "$PKG_DIR/$1")
    install_pkgs "${pkgs[@]}"
}

enable_service() { run sudo systemctl enable "$@" || warn "Could not enable: $*"; }

# =============================================================================
step "0. Check the environment"
# =============================================================================
[[ $EUID -ne 0 ]] || die "Run as a regular user: bash post-install.sh"
command -v pacman >/dev/null || die "This script requires Arch Linux."
has_internet || die "Connect to the internet first. Use nmtui for Wi-Fi."
hardware_summary
vendor_hints

if [[ $DRY_RUN != 1 ]]; then
    info "Authenticate with sudo to install system packages and configuration."
    sudo -v
    ( while kill -0 "$$" 2>/dev/null; do sudo -n true; sleep 50; done ) 2>/dev/null &
    sudo_keepalive=$!
    trap 'kill "$sudo_keepalive" 2>/dev/null || true' EXIT
fi

echo
info "Choose software groups. Press Enter for the displayed default."
WANT_KDE=0; WANT_LANGS=0; WANT_DEV=0; WANT_DB=0; WANT_NETSEC=0; WANT_OFFICE=0; WANT_ZALO_AUR=0
ask_yn "  KDE Plasma (fallback session, ~2–3 GB)?"            && WANT_KDE=1
ask_yn "  Programming languages (C/C++, Python, JS, Java, C#, PHP, Go, Rust...)?" && WANT_LANGS=1
ask_yn "  Development tools (VS Code, Postman, Docker, GitHub CLI)?" && WANT_DEV=1
ask_yn "  Databases (MariaDB, PostgreSQL, SQLite, Valkey, DBeaver)?" && WANT_DB=1
ask_yn "  Networking and virtualization (nmap, Wireshark, QEMU/virt-manager)?" && WANT_NETSEC=1
ask_yn "  Office and PDFs (WPS, ONLYOFFICE, Microsoft fonts, Obsidian, PDF tools)?" && WANT_OFFICE=1
WANT_HARDEN=0
ask_yn "  Apply system hardening (AppArmor, encrypted DNS, screen locking)?" && WANT_HARDEN=1
ask_yn "  Install the unofficial Zalo AUR client? You can use Zalo Web instead." N && WANT_ZALO_AUR=1

GIT_NAME="$(git config --global user.name 2>/dev/null || true)"
GIT_EMAIL="$(git config --global user.email 2>/dev/null || true)"
[[ -n "$GIT_NAME"  ]] || GIT_NAME="$(ask_text "Git display name" "")"
[[ -n "$GIT_EMAIL" ]] || GIT_EMAIL="$(ask_text "GitHub email" "")"

# =============================================================================
step "1. Configure pacman and install the paru AUR helper"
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
ok "paru is ready"

# =============================================================================
step "2. Hardware and drivers"
# =============================================================================
mapfile -t HW_PKGS < <(detect_hardware_packages)
install_pkgs "${HW_PKGS[@]}"

# =============================================================================
step "3. Base tools and the Hyprland desktop"
# =============================================================================
install_list core.txt
install_list desktop.txt
install_pkgs libnotify jq

# ---- DMS (Dux Modular Shell / DankMaterialShell) ----
if ! command -v dms >/dev/null; then
    DMS_PKG=""
    for cand in dux-shell dux-shell-bin dms-shell dms-shell-bin; do
        if paru -Si "$cand" >/dev/null 2>&1; then DMS_PKG="$cand"; break; fi
    done
    if [[ -n "$DMS_PKG" ]]; then
        info "Install DMS from package: $DMS_PKG"
        install_pkgs "$DMS_PKG"
    else
        MISSING+=("DMS (see https://github.com/duxlabs-dev/dux-shell)")
    fi
fi

# =============================================================================
step "4. Selected software groups"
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
step "5. System services"
# =============================================================================
enable_service sddm.service
enable_service bluetooth.service
enable_service power-profiles-daemon.service
enable_service ufw.service
run sudo ufw default deny incoming
run sudo ufw default allow outgoing
run sudo ufw --force enable

if command -v docker >/dev/null; then
    info "Docker remains on demand. Start docker.service explicitly when needed."
fi
if command -v virsh >/dev/null; then
    enable_service libvirtd.socket
    run sudo usermod -aG libvirt "$USER"
    run_sh "grep -q '^firewall_backend' /etc/libvirt/network.conf 2>/dev/null || echo 'firewall_backend = \"nftables\"' | sudo tee -a /etc/libvirt/network.conf >/dev/null"
fi
if command -v wireshark >/dev/null; then
    run sudo usermod -aG wireshark "$USER"
fi

if command -v mariadb-install-db >/dev/null && [[ ! -d /var/lib/mysql/mysql ]]; then
    run sudo chattr +C /var/lib/mysql || true
    run sudo mariadb-install-db --user=mysql --basedir=/usr --datadir=/var/lib/mysql
fi
if command -v initdb >/dev/null && [[ ! -f /var/lib/postgres/data/PG_VERSION ]]; then
    run sudo chattr +C /var/lib/postgres/data || true
    run sudo -iu postgres initdb -D /var/lib/postgres/data --locale=C.UTF-8 --encoding=UTF8
fi

camera_rule="$REPO_DIR/system/sudoers.d/20-camera"
run sudo visudo -cqf "$camera_rule"
run sudo install -m 440 "$camera_rule" /etc/sudoers.d/20-camera

flatpak_apps=(org.mozilla.firefox org.kde.haruna com.super_productivity.SuperProductivity)
if [[ $DRY_RUN == 1 ]] || command -v flatpak >/dev/null; then
    if run flatpak --user remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo; then
        for app in "${flatpak_apps[@]}"; do
            if ! flatpak --user info "$app" >/dev/null 2>&1; then
                run flatpak --user install --noninteractive --assumeyes flathub "$app" ||
                    MISSING+=("Flatpak: $app")
            fi
        done
    else
        MISSING+=("Flatpak: Flathub")
    fi
else
    MISSING+=("${flatpak_apps[@]/#/Flatpak: }")
fi

# =============================================================================
step "6. Plymouth and boot configuration"
# =============================================================================
install_pkgs plymouth
if ! grep -q 'plymouth' /etc/mkinitcpio.conf; then
    run sudo sed -i 's/^HOOKS=(base systemd /HOOKS=(base systemd plymouth /' /etc/mkinitcpio.conf
fi
run sudo plymouth-set-default-theme bgrt
run sudo mkinitcpio -P
if [[ ! -x /etc/initcpio/post/90-arch-lts-uki && -f /etc/default/grub ]] && command -v grub-mkconfig >/dev/null; then
    run sudo grub-mkconfig -o /boot/grub/grub.cfg
fi

# =============================================================================
step "7. Link dotfiles with GNU Stow"
# =============================================================================
run chmod +x "$REPO_DIR"/*.sh "$REPO_DIR"/scripts/*.sh "$REPO_DIR"/dotfiles/bin/dot-local/bin/* "$REPO_DIR"/dotfiles/hypr/dot-config/hypr/scripts/*.sh
run xdg-user-dirs-update
run mkdir -p "$HOME"/{Projects,Datasets,Labs,Pictures/Screenshots,Videos/Recordings,Videos/Replays,.local/bin}

backup_dir="$HOME/.dotfiles-backup/$(date +%Y%m%d-%H%M%S)"
for pkg in "$REPO_DIR"/dotfiles/*/; do
    name="$(basename "$pkg")"
    # Seed bundled app preferences once. Keep user edits on subsequent runs.
    if [[ $name == ghostty || $name == vscode ]]; then
        continue
    fi
    while IFS= read -r -d '' f; do
        rel="${f#"$pkg"}"
        rel="$(sed -E 's#(^|/)dot-#\1.#g' <<<"$rel")"     # dot-config → .config
        target="$HOME/$rel"
        if [[ -e "$target" && ! -L "$target" ]]; then
            run mkdir -p "$backup_dir/$(dirname "$rel")"
            run mv "$target" "$backup_dir/$rel"
        fi
    done < <(find "$pkg" -type f -print0)
    run stow --dotfiles --no-folding -d "$REPO_DIR/dotfiles" -t "$HOME" -R "$name"
done
[[ -d "$backup_dir" ]] && info "Previous files were saved under: $backup_dir"
ok "Dotfiles linked"

copy_if_absent() { [[ -e "$2" ]] || { run mkdir -p "$(dirname "$2")"; run cp "$1" "$2"; }; }
for f in "$REPO_DIR"/templates/hypr-dms/*.lua; do
    copy_if_absent "$f" "$HOME/.config/hypr/dms/$(basename "$f")"
done
copy_if_absent "$REPO_DIR/dotfiles/ghostty/dot-config/ghostty/config" "$HOME/.config/ghostty/config"
copy_if_absent "$REPO_DIR/dotfiles/vscode/dot-config/Code/User/settings.json" "$HOME/.config/Code/User/settings.json"
copy_if_absent "$REPO_DIR/templates/ghostty-dankcolors" "$HOME/.config/ghostty/themes/dankcolors"
copy_if_absent "$REPO_DIR/templates/fcitx5-config"      "$HOME/.config/fcitx5/config"
copy_if_absent "$REPO_DIR/templates/fcitx5-profile"     "$HOME/.config/fcitx5/profile"
dms_settings="$HOME/.config/dms/settings.json"
if [[ ! -e "$dms_settings" && ! -L "$dms_settings" ]]; then
    copy_if_absent "$REPO_DIR/templates/dms-settings.json" "$dms_settings"
    run bash "$REPO_DIR/scripts/install-dms-overlay.sh" ||
        warn "DMS overlay unavailable. Retry with bash scripts/install-dms-overlay.sh after checking the DMS version."
fi
copy_if_absent "$REPO_DIR/templates/dms-plugin-settings.json" "$HOME/.config/dms/plugin_settings.json"

run bash "$REPO_DIR/scripts/build-workspace-wheel.sh" ||
    warn "Workspace wheel plugin could not be built. Use the standard wheel and launcher shortcuts."
run bash "$REPO_DIR/scripts/build-native-frame.sh" ||
    warn "Could not build the window controls. Run bash scripts/build-native-frame.sh to retry."
run bash "$REPO_DIR/scripts/build-window-wheel-zoom.sh" ||
    warn "Window zoom plugin could not be built. Ctrl + Shift + scroll will be unavailable."
run bash "$REPO_DIR/scripts/build-float-drag.sh" ||
    warn "Could not build float-drag. Hold Super while dragging to move or resize."

for v in gtk-3.0 gtk-4.0; do
    ini="$HOME/.config/$v/settings.ini"
    [[ -f "$ini" ]] || write_file "$ini" <<<"[Settings]"
    run_sh "grep -q '^gtk-im-module' '$ini' || echo 'gtk-im-module=fcitx' >> '$ini'"
done

run_sh "gsettings set org.gnome.desktop.interface icon-theme 'Papirus-Dark' 2>/dev/null || true"
run_sh "gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark' 2>/dev/null || true"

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
run systemctl --user daemon-reload || warn "Could not reload user services."
run systemctl --user enable arch-dms-update.timer ||
    warn "DMS overlay login check could not be enabled."
run systemctl --user add-wants hyprland-session.target dms.service ||
    warn "Could not link dms.service. In Hyprland, run: dms systemd enable"

# Preserve explicit user associations, including desktop-specific overrides.
has_user_default() {
    local file
    for file in "${XDG_CONFIG_HOME:-$HOME/.config}"/{,*-}mimeapps.list \
                "${XDG_DATA_HOME:-$HOME/.local/share}"/applications/{,*-}mimeapps.list; do
        [[ -f $file ]] || continue
        awk -v mime="$1" '/^\[/ { defaults = ($0 == "[Default Applications]") }
            defaults && index($0, mime "=") == 1 { found=1 }
            END { exit !found }' "$file" && return 0
    done
    return 1
}
seed_mime() {
    local desktop=$1 mime
    shift
    for mime in "$@"; do
        has_user_default "$mime" || run xdg-mime default "$desktop" "$mime" || warn "Could not set $mime"
    done
}
if ! has_user_default x-scheme-handler/https && ! has_user_default x-scheme-handler/http && ! has_user_default text/html; then
    run_sh "xdg-settings set default-web-browser brave-browser.desktop 2>/dev/null || true"
fi
seed_mime org.kde.dolphin.desktop inode/directory
seed_mime org.kde.okular.desktop application/pdf

if [[ $DRY_RUN == 1 || -f /usr/share/applications/org.kde.gwenview.desktop ]]; then
    seed_mime org.kde.gwenview.desktop \
        image/avif image/bmp image/gif image/heif image/jpeg image/jxl \
        image/png image/svg+xml image/tiff image/webp ||
        warn "Could not set Gwenview as the image viewer."
fi
if [[ $DRY_RUN == 1 ]] || flatpak --user info org.kde.haruna >/dev/null 2>&1; then
    seed_mime org.kde.haruna.desktop \
        video/mp4 video/x-matroska video/mpeg video/ogg video/quicktime \
        video/vnd.avi video/x-msvideo video/mp2t video/webm video/x-ms-wmv ||
        warn "Could not set Haruna as the video player."
fi

# Git
[[ -n "$GIT_NAME"  ]] && run git config --global user.name "$GIT_NAME"
[[ -n "$GIT_EMAIL" ]] && run git config --global user.email "$GIT_EMAIL"
run git config --global init.defaultBranch main
run git config --global pull.rebase false
git config --global --get core.editor >/dev/null || run git config --global core.editor nvim

# =============================================================================
step "8. Language-specific tooling"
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
step "9. System hardening"
# =============================================================================
if (( WANT_HARDEN )); then
    bash "$REPO_DIR/scripts/harden.sh"
else
    warn "Hardening skipped. Apply it later with: bash ~/arch-setup/scripts/harden.sh"
fi

# =============================================================================
run bash "$REPO_DIR/scripts/share-desktop.sh" ||
    warn "Shared desktop setup failed. Retry with bash scripts/share-desktop.sh."

step "10. Take a post-install snapshot"
# =============================================================================
run sudo snapper -c root create -d "After desktop setup" || true

# =============================================================================
echo
ok "Stage 2 complete"
# =============================================================================
if (( ${#MISSING[@]} )); then
    warn "Some packages or extensions could not be installed:"
    for m in "${MISSING[@]}"; do echo "    - $m"; done
    echo "  Review the log and retry: bash post-install.sh"
fi
cat <<EOF

Next steps
  1. Reboot:  reboot
  2. Select the Hyprland session on the login screen.
  3. Super + /       → show all keybindings
     Super + Ctrl    → open the app launcher with the workspace wheel plugin
     Super + Space   → switch between Bamboo and US English
     Alt + Space     → open the Spotlight bar
     Super + ,       → open DMS settings
  4. Check security:  security-check
  5. Optional Kali VM:  bash ~/arch-setup/scripts/setup-kali-vm.sh
  6. Optional signed UKI and Secure Boot:  bash ~/arch-setup/scripts/secure-boot.sh
  7. Update the Arch host:  update

EOF
