# Arch Setup

Reproduce an Arch Linux laptop with Hyprland, Dux Modular Shell (DMS), an encrypted Btrfs system, and a directly bootable signed Arch LTS image. The repository contains reusable configuration, maintenance commands and recovery procedures.

| Area | Reference configuration |
| --- | --- |
| Storage | GPT, a FAT32 EFI System Partition at `/boot`, and LUKS2-encrypted Btrfs |
| Boot | Arch LTS UKI signed with a locally generated key. The reference machine has a second signed boot path at `/EFI/BOOT/BOOTX64.EFI`. |
| Desktop | Hyprland, DMS, PipeWire, Ghostty and Dolphin. KDE Plasma is an optional fallback session. |
| Maintenance | Snapper and snap-pac for system snapshots, weekly TRIM, zram, and an Arch update helper |
| Security | UFW with incoming and forwarded traffic denied by default, AppArmor, DNS over TLS, and a locked root account |
| Virtualization | On-demand Docker and a Kali guest with 2 vCPUs, 4 GiB of RAM, and QEMU user networking |

## Install on an unused disk

Back up your data and boot the [Arch installation media](https://archlinux.org/download/) in UEFI mode. The installer permanently erases the selected disk. It requires an explicit disk choice and confirmation, excludes USB and removable storage, and stops when it cannot resolve the ArchISO boot disk. Read the printed disk model and capacity before confirming.

```bash
iwctl
pacman -Sy git
git clone https://github.com/ngogiabao-310305/arch-setup.git
cd arch-setup
bash install.sh --dry-run
bash install.sh
umount -R /mnt
reboot
```

If the firmware has no writable NVRAM space, the normal installer stops before erasing any disk. Use `--no-nvram` only when you have confirmed the machine can boot an EFI loader from the standard fallback path. Keep rescue media available.

The first stage creates the EFI partition, LUKS2 container and Btrfs subvolumes. It installs GRUB as the initial loader, with both regular and LTS kernels. After booting the encrypted system, sign in as your normal user and run the second stage.

```bash
nmtui
cd ~/arch-setup
bash post-install.sh
```

Desktop setup installs the system update plugin and sets the volume scroll step to 1%. It leaves colors, wallpaper, bar and dock layout, cursor, idle timers and battery limits to each user. Existing DMS settings and session files are preserved. On a fresh profile, setup also tries to install the DMS features described below. If the overlay is unavailable, DMS uses its standard interface.

Use `--all` to select every software group or `--dry-run` to preview the commands. Community AUR packages may require review. The second stage links repository-owned configuration with GNU Stow and saves conflicting regular files under `~/.dotfiles-backup/`. DMS keeps generated Hyprland configuration in `~/.config/hypr/dms/`.

### Shared desktop for additional accounts

Stage 2 also prepares `/etc/skel` for new local accounts created with a home directory. Select Hyprland at login. Shortcuts, helper scripts, DMS update plugin and Hyprland plugins use a shared release under `/usr/local/share/arch-setup/current`. Each account keeps its own DMS settings, wallpaper, bar, dock and keyboard overrides in `~/.config/hypr/dms/binds-user.lua`. Administrative actions still require authorization.

To enroll an existing local account, sign that account out and run `bash scripts/share-desktop.sh USERNAME` from the repository as an administrator. Do not run the full installer again. Conflicting managed files are moved to that user's `~/.local/state/arch-setup-profile/`. Existing DMS settings and plugin preferences are kept. Enable System Updates in DMS if needed.

After updating the checkout or upgrading Hyprland, rerun the command to rebuild the shared plugins and refresh links. The original installer's own Stow profile stays separate. Restart sessions to use the new release. Run `bash scripts/share-desktop.sh --undo USERNAME` to reverse the latest profile changes, or omit USERNAME to reverse the latest skeleton changes. This leaves shared releases in place for other accounts.

### Automatic DMS overlay updates

After an Arch update through `update` or the DMS Updates panel, the desktop user checks for a version change. A user timer checks again 90 seconds after Hyprland starts, including for other users after a system upgrade. A matching version needs no download. A direct pacman upgrade is picked up on the next login.

The updater downloads the matching stable Dux Shell tag, applies the bundled patch and optional private `~/.local/share/arch-setup/dms/personal.patch` without fuzzy matching, then compiles the affected QML with DMS. Run `~/.local/bin/update-dms-overlay --check` in an unlocked session to rebuild and verify without switching. Changes to a live UI source tree must be kept as patches to carry forward.

On success the user's DMS restarts. The original overlay remains in place. The previous release and a copy of settings and session data are retained under `~/.local/share/arch-setup/dms`. If startup fails, the updater tries to switch back. This does not downgrade the installed DMS package. If a release breaks the patch, review the error, update the patch and rerun `~/.local/bin/update-dms-overlay`.

### Enable direct Secure Boot

On a fresh installation, confirm that the LTS kernel boots the encrypted system before preparing the signed UKI. Use the GRUB menu to select LTS if needed.

```bash
sudo bash scripts/secure-boot.sh --prepare
bash scripts/secure-boot.sh --status
```

The script builds and checks the UKI, stores the signing material under root-only `/etc/secure-boot-arch`, and installs a mkinitcpio post hook. On a fresh setup, the script writes `/EFI/Arch/arch-lts.efi` and the public `ArchBoot.cer` on the ESP. Append the public certificate to the firmware's Authorized Signatures database (`db`) and add a boot option for the UKI through the firmware UI. Confirm one boot with Secure Boot enabled before promoting the entry in the boot order. Follow the firmware's instructions for appending the certificate while retaining its existing keys. [UEFI Secure Boot on Arch](https://wiki.archlinux.org/title/Unified_Extensible_Firmware_Interface/Secure_Boot)

For an existing direct UKI installation, read the path shown by `efibootmgr -v`. Pass that path with `--primary`, using forward slashes. The reference machine uses `/EFI/ArchTest/arch-lts-6.18.67-1-lts.efi` as a fixed filename even when the embedded kernel version changes. Use `--manage-fallback` only after `/EFI/BOOT/BOOTX64.EFI` has been verified to boot and is signed by the same certificate. The current image and fallback are verified before replacement. This repository never includes private signing keys. Store a separate protected copy of any signing material you need for recovery.

Firmware storage may be full even when the FAT32 ESP has free space. On the reference machine, both **Arch LTS UKI** and **UEFI OS** have booted with Secure Boot enabled. NVRAM still reports zero usable bytes. If the firmware reports insufficient space, preserve working boot entries and keys. Try recovery with the existing one-time boot menu before changing NVRAM.

### Desktop features and customization

Keyboard navigation in the power menu, launcher, clipboard, notifications and other lists keeps the row background consistent. The selected row uses an outline that follows the theme’s border color. The launcher and dropdowns use their own frame colors. Active settings and warning colors remain visible.

- Select **Hyprland** in the login screen. Select **Plasma** to troubleshoot a broken Hyprland configuration.
- The desktop setup installs Firefox, Haruna and Super Productivity from Flathub for your user account. Brave remains the default browser for web links.
- Double-click a local image in Dolphin to open it in **Gwenview**. Use **Space** and **Backspace** to move through the folder. Videos open in **Haruna**, which builds a playlist from the other videos in the same folder.
- The volume keys adjust the active speakers or headphones in one-percentage-point steps. New DMS configurations use the same step for scrolling. For an existing configuration, set **Volume step** to **1** in the DMS media player settings.
- Open **Cursor Color** from the app launcher to preview and choose the Bibata Modern fill and outline colors. After the first color change, select **Bibata-Modern-Custom** under **Wallpaper & colors → Cursor → Theme** in DMS. Each later change updates that same theme. Some running apps may need to be reopened to pick up the new colors.
- Hold **Super** and scroll to browse workspaces in either direction. Slow scrolling moves in shorter increments, while faster scrolling travels farther per turn. Workspaces **1–10** stay available while empty. If you pause between workspaces, the preview stays in place until you release **Super**. Desktop setup builds the wheel plugin, which was verified with Hyprland **0.57.2**. After a Hyprland upgrade, rebuild it with `bash scripts/build-workspace-wheel.sh` and sign in again. The basic wheel shortcut works without the plugin.
- Hold **Ctrl + Shift** and scroll up over a tiled window to enlarge it or down to shrink it. Move the pointer to another tile while holding the keys to transfer the zoom level and return the previous window to its tile. Release either key at or above halfway to maximize the selected window, or below halfway to restore its original size. Desktop setup builds this plugin. After a Hyprland upgrade, run `bash scripts/build-window-wheel-zoom.sh` and sign in again.
- DMS dashboard → **Updates** launches separate Arch and Kali update dialogs. Enable **System Updates** in DMS plugin settings if the tab is hidden.
- The DMS overlay includes grouped rows in the focused window menu, audio controls, palette editor, Qt palette sync, window overview and settings adjustments. The Calendar card displays local tasks even without a calendar backend. To retry a missing overlay on Dux Shell, run `bash scripts/install-dms-overlay.sh`. The installer uses the release tag matching the installed DMS version and the shared controls referenced by that tag. Add **Airplane mode** from the Control Center widget library on systems with rfkill support. The installer checks the tag and pins the original v2.2.1 revision, applies the patch, and stops if a local overlay already exists. Restart DMS after a successful installation.
- With the overlay, the lock screen starts with just the wallpaper. Click or press a key to reveal the widgets and password field. The first key only reveals the field. Clicking empty space clears the entry and hides the widgets. Use `Super + X` for power options while locked.
- CPU and memory usage refresh every 3 seconds in Power Saver, 2 seconds in Balanced and 1 second in Performance or while the monitor is open. Memory use follows Linux `MemTotal - MemAvailable`. To keep rounded corners when windows are maximized, turn off **Maximize detection** in DMS.
- The overlay reads the Intel CPU package sensor directly when `coretemp` is available. The display samples once per second while a CPU widget is active and every two seconds in power-saver mode. Systems without a readable Intel package sensor use the standard DMS reading.
- Choose your own colors in DMS. The overlay palette editor saves your changes in `~/.config/dms/custom-palette.json` in your home directory.
- Desktop setup builds two window control plugins. They keep the maximize and restore buttons in sync in Brave and ChatGPT and add Brave-style minimize, maximize and close buttons when a narrow tile clips the title bar. Right-click the added controls to see what is underneath until the pointer moves away. After upgrading Hyprland, run `bash scripts/build-native-frame.sh` and sign in again.
- Each minimized window gets its own temporary workspace. With the DMS overlay above, selecting the window in the Dock returns it to its original workspace. The regular scratchpad stays separate.
- Run `fcitx5-configtool` to configure the optional Bamboo input method. The repository is written in English.

| Shortcut | Action |
| --- | --- |
| `Super + Ctrl` | App launcher on release, with the workspace wheel plugin |
| `Super + Space` | Switch between Bamboo and US English across applications and remember the choice after login |
| `Alt + Space` | Open the Spotlight bar |
| `Super + scroll` / three-finger horizontal swipe | Browse workspaces |
| `Ctrl + Shift + scroll` | Zoom the window under the pointer |
| `Super + 1–9` / `Super + 0` | Jump to workspace 1–9 or 10 |
| `Super + Alt + 1–9` / `Super + Alt + 0` | Jump to workspace 11–19 or 20 |
| `Super + Alt + G` | Jump to a workspace by number |
| `Super + /` | Keybinding reference |
| `Super + ,` | DMS settings |
| `Super + E` | Dolphin |
| `Super + T` | Ghostty |
| `Super + L` | Lock the session |
| `Prt Sc` | Capture the focused display immediately |
| `Super + Shift + S` | Drag to capture immediately, or choose **Record screen**, select an area or **Full screen**, then press **Start** |
| `Super + Alt + R` | Toggle screen recording |
| `Super + Alt + P` / `Super + Alt + S` | Toggle replay and save the recent clip |

For a large screenshot on a touchpad, tap twice and drag on the second tap. Lift and quickly reposition your finger to keep dragging. A selection one pixel wide or high cancels the capture and leaves the clipboard unchanged.

For a region recording, the border sits outside the video. Red means recording and amber means paused. Choose **Capture** before starting to switch back to screenshots.

## Maintain the system

Fresh installs schedule Pacman cache cleanup for Tuesday at midnight local time, after Monday updates. The timer keeps the two most recent versions of each package. Systemd can delay the run by up to an hour and catches up after a missed run. Check the next run with `systemctl list-timers paccache.timer`.

| Command | Use |
| --- | --- |
| `update` | Read Arch news, check upgrades, and run the configured Topgrade steps |
| `checkupdates` / `paru -Qua` | Preview repository and AUR updates |
| `security-check` | Review local security controls, listening sockets and Arch advisories |
| `snaps` | List Snapper system snapshots |
| `hyprctl configerrors` | Show Hyprland configuration errors |
| `bash scripts/secure-boot.sh --status` | Inspect Secure Boot, boot entries and EFI space |

Docker remains off until explicitly started. The profile binds published interfaces to loopback by default. Access through the `docker` group is privileged. KDE Connect discovery can be enabled for a trusted local network by adding source-scoped UFW rules for TCP and UDP ports 1714–1764. Use this host's local subnet and interface instead of opening those ports globally.

### Kali guest

Download the official QEMU archive and verify the signed checksum manifest following [Kali's download verification guide](https://www.kali.org/docs/introduction/download-images-securely/). Pass its verified SHA-256 and the local archive to the importer.

```bash
bash scripts/setup-kali-vm.sh ~/Downloads/kali-linux-qemu-amd64.7z VERIFIED_SHA256
```

The importer creates one standalone Kali VM with user-mode NAT, no port forwarding, and a QEMU guest-agent channel. Open it in virt-manager, set a new guest password, enable `qemu-guest-agent` inside Kali to use the dashboard updater, then shut it down normally before taking a baseline snapshot. The reference VM's existing snapshot is named `sach`.

## Back up and recover

Use `lsblk -f` to identify the mounted USB data partition. Set `backup_dir` to an existing writable directory on it. The example label and directory are placeholders. Run the script as your desktop user and keep the GPG passphrase separate from the USB. Each archive is decrypted and checked before its final name is assigned.

```bash
backup_dir="/run/media/$USER/YOUR_USB_LABEL/Backups"
bash scripts/backup-to-usb.sh "$backup_dir" config
bash scripts/backup-to-usb.sh "$backup_dir" efi
```

The `config` archive includes the local `~/arch-setup` checkout, desktop settings, session layout, Hyprland plugins and DMS overlay. Back up any external symlink targets separately if you cloned elsewhere. Use `personal` in place of `config` to include common personal folders too. Review [the file list](scripts/backup-to-usb.sh) before use.

EFI backup covers the mounted ESP. Snapper covers the root subvolume. Protect your LUKS header, signing key, VM disks and Docker volumes independently if you need to recover them after disk failure. Use a separate drive when possible.

```bash
gpg --decrypt /path/to/arch-efi-backup.tar.gz.gpg | tar -tzf -
```

If the primary UKI fails, select the tested **UEFI OS** option from the one-time UEFI boot menu. If both internal paths fail, use trusted rescue media and identify the partitions with `lsblk -f` before unlocking LUKS or mounting the ESP. The reference Arch ISO USB has an unsigned loader and requires a firmware configuration that permits it. Keep the firmware recovery path and the encrypted archive passphrase available before changing Secure Boot keys.

For a desktop-only error, use the Plasma session or a text console with `Ctrl + Alt + F3`. For a system rollback, inspect `snapper -c root list` and match the selected snapshot to the kernel and UKI you intend to boot.

## Repository layout

- `install.sh` and `post-install.sh` provision the encrypted base and desktop.
- `packages/` lists the base and optional package groups.
- `dotfiles/` contains shell, desktop, DMS plugin and user-service configuration.
- `system/` contains the system policy and signed UKI hook.
- `templates/` contains starter desktop files and the pinned Dux Shell patch.
- `scripts/` contains host setup, backup and guest-management helpers.

The Hyprland templates and Dux Shell overlay reuse MIT-licensed upstream code. See [the Hyprland template license](templates/hypr-dms/LICENSE-DMS) and [the overlay license](templates/dms-overlay/LICENSE).
