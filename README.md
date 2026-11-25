# arch-setup

Cấu hình Arch Linux **build lại được trên mọi máy**: Hyprland + DMS, mã hóa ổ đĩa, snapshot, bộ công cụ cho sinh viên CNTT (AI + bảo mật).

| Thành phần | Lựa chọn |
|---|---|
| Hệ thống | Arch Linux · LUKS2 (mã hóa) · btrfs + snapper (snapshot) · GRUB · zram · kernel `linux` + `linux-lts` dự phòng |
| Giao diện | Hyprland (config Lua) · DMS (Dux Modular Shell) · Ghostty · zsh + starship · Dolphin |
| Dự phòng | KDE Plasma (chọn ở màn hình đăng nhập) · snapshot trong menu GRUB |
| Phần mềm | xem thư mục [`packages/`](packages/) |

---

## Cài đặt trên máy mới

### Chuẩn bị
- [ ] **Sao lưu dữ liệu**: ổ cứng sẽ bị xóa sạch
- [ ] USB ≥ 8 GB, ghi ISO từ [archlinux.org/download](https://archlinux.org/download/) bằng Rufus (chế độ **DD**) hoặc Ventoy
- [ ] BIOS: bật **UEFI**, tắt **Secure Boot**, tắt Legacy/CSM
- [ ] Cắm sạc, có điện thoại bên cạnh để đọc hướng dẫn

### Giai đoạn 1: cài nền (từ USB)
```bash
iwctl                                   # kết nối Wi-Fi:
#   station wlan0 scan
#   station wlan0 get-networks
#   station wlan0 connect "TÊN_WIFI"
#   exit
pacman -Sy git
git clone https://github.com/ngogiabao-310305/arch-setup
cd arch-setup
bash install.sh --dry-run                 # chạy thử, đọc kỹ những gì sẽ làm
bash install.sh                         # cài thật
umount -R /mnt && reboot
```

### Giai đoạn 2: phần mềm + giao diện
Nhập mật khẩu mã hóa ổ → đăng nhập ở màn hình đen (dòng lệnh) → kết nối mạng:
```bash
nmtui                                   # chọn "Activate a connection"
cd ~/arch-setup
bash post-install.sh                    # hỏi từng nhóm phần mềm (hoặc --all)
reboot
```
Ở màn hình đăng nhập, chọn phiên **Hyprland**.

### Giai đoạn 3 (tùy chọn)
```bash
security-check                                  # kiểm tra bảo mật
bash ~/arch-setup/scripts/setup-kali-vm.sh      # máy ảo Kali
bash ~/arch-setup/scripts/secure-boot.sh        # Secure Boot (nâng cao, làm sau khi máy chạy ổn)
```

---

## Dùng hằng ngày

| Phím | Chức năng |
|---|---|
| `Super + Space` | Mở ứng dụng / tìm kiếm |
| `Super + /` | **Bảng tất cả phím tắt** |
| `Super + ,` hoặc `Super + I` | Cài đặt DMS (hình nền, theme, màu…) |
| `Super + A` | Control Center (Wi-Fi, Bluetooth, âm thanh…) |
| `Super + E` / `Super + B` / `Super + C` | Dolphin / Brave / VS Code |
| `Super + T` hoặc `Super + Enter` | Terminal (Ghostty) |
| `Super + Q` hoặc `Alt + F4` | Đóng cửa sổ |
| `Alt + Tab` | Chuyển cửa sổ |
| `Super + Tab` | Tổng quan workspace |
| `Super + 1…9` | Chuyển workspace (`+ Shift`: chuyển cửa sổ sang) |
| `Super + F` | Phóng to cửa sổ |
| `Super + Shift + T` | Bật/tắt cửa sổ nổi |
| `Super + kéo chuột trái / phải` | Di chuyển / đổi kích thước cửa sổ |
| `Super + L` | Khóa màn hình |
| `Super + V` | Lịch sử clipboard |
| `Print` / `Ctrl+Print` / `Alt+Print` | Chụp vùng / màn hình / cửa sổ |
| `Super + Shift + S` | Chụp vùng + vẽ chú thích (Satty) |
| `Super + Alt + R` | Bắt đầu / dừng quay màn hình |
| `Super + Alt + P` → `Super + Alt + S` | Bật replay → lưu 60 giây vừa qua |
| `Super + Alt + C` | Bật / tắt camera |
| `Ctrl + Shift + Esc` | Trình quản lý tiến trình |
| `Super + X` | Menu nguồn (tắt máy, khởi động lại, đăng xuất) |

**Lệnh hữu ích**

| Lệnh | Tác dụng |
|---|---|
| `update` | Cập nhật toàn bộ máy (nên chạy 1 lần/tuần) |
| `snaps` | Xem danh sách snapshot |
| `errors` | Xem lỗi kể từ lần khởi động này |
| `pdf-compress file.pdf` | Nén PDF trước khi nộp |
| `hyprctl configerrors` | Xem lỗi config Hyprland |
| `tldr <lệnh>` | Ví dụ ngắn gọn cách dùng một lệnh |

---

## Khi có sự cố

| Tình huống | Cách xử lý |
|---|---|
| Thanh **đỏ** ở đầu màn hình sau khi cập nhật | `hyprctl configerrors` → sửa file trong `dotfiles/hypr/dot-config/hypr/user/` theo changelog Hyprland |
| Cập nhật xong hỏng, đang gấp | Khởi động lại → menu GRUB → **Arch Linux snapshots** → chọn bản trước khi cập nhật. Vào được rồi thì chạy `sudo snapper rollback` để giữ luôn bản đó. |
| Hyprland không lên | Màn hình đăng nhập → chọn phiên **Plasma (Wayland)** |
| Màn hình đen hoàn toàn | `Ctrl + Alt + F3` → đăng nhập dòng lệnh → `errors` để xem lỗi |
| Không boot được | Boot USB Arch → `cryptsetup open /dev/nvme0n1p2 cryptroot` → `mount -o subvol=@ /dev/mapper/cryptroot /mnt` → `mount /dev/nvme0n1p1 /mnt/boot` → `arch-chroot /mnt` |
| Không gõ được tiếng Việt | `fcitx5-configtool` → kiểm tra có **Bamboo**. Chuyển Anh/Việt: `Ctrl + Space` |

---

## Tùy chỉnh và đồng bộ

Mọi file trong `dotfiles/` được **symlink** vào `~` bằng GNU Stow, nên sửa file trong `~/.config` cũng chính là sửa file trong repo.

```bash
cd ~/arch-setup
git status                    # xem đã thay đổi gì
git add -A
git commit -m "mô tả thay đổi"
git push                      # đưa lên GitHub
```

- **Thêm phần mềm:** thêm tên gói vào file phù hợp trong `packages/`, rồi chạy lại `bash post-install.sh`
- **Thêm phím tắt:** `dotfiles/hypr/dot-config/hypr/user/binds.lua`
- **Hình nền, màu, bố cục, animation:** dùng giao diện DMS (`Super + ,`). Các file này nằm trong `~/.config/hypr/dms/` và **không** đưa lên Git.

## Cấu trúc

```
install.sh            Giai đoạn 1 (từ USB): phân vùng, LUKS, btrfs, hệ thống nền, GRUB
post-install.sh       Giai đoạn 2: phần mềm, dịch vụ, dotfiles
lib/                  Hàm dùng chung, nhận diện phần cứng
packages/*.txt        Danh sách gói theo nhóm (gói không có ở kho chính thức tự lấy từ AUR)
dotfiles/<app>/       Cấu hình cá nhân (Stow; "dot-config" = ~/.config)
templates/            File mẫu: chép 1 lần, sau đó app tự quản lý
system/               Cấu hình bảo mật hệ thống (/etc) — harden.sh cài vào máy
scripts/              harden.sh (bảo mật), secure-boot.sh, setup-kali-vm.sh
```

## Bảo mật

### Các lớp bảo vệ
| Lớp | Cách làm | Bảo vệ khỏi |
|---|---|---|
| Mã hóa ổ đĩa | LUKS2 toàn bộ hệ thống | Mất/bị trộm laptop |
| Tài khoản | `root` bị khóa, quản trị qua `sudo` (hỏi lại sau 5 phút), `su` chỉ cho nhóm `wheel`, nhập sai 5 lần thì khóa 5 phút | Đoán mật khẩu, leo thang đặc quyền |
| Tự khóa màn hình | 10 phút (cắm sạc) / 5 phút (pin) / khi gập máy. Chặn mở khóa bằng lệnh (malware không tự mở được). | Người khác dùng máy khi bạn rời đi |
| Kernel | sysctl + tham số khởi động: ẩn địa chỉ kernel, chặn eBPF/kexec, xóa RAM khi giải phóng, ngẫu nhiên hóa bộ nhớ | Khai thác lỗ hổng kernel |
| AppArmor | Giới hạn quyền từng chương trình | Chương trình bị chiếm quyền phá hệ thống |
| Module kernel | Chặn giao thức/hệ thống file cũ, chặn FireWire (đọc trộm RAM) | Lỗ hổng trong code ít được bảo trì |
| Firewall | `ufw` chặn mọi kết nối **vào**; mạng lab cách ly chỉ được DHCP/DNS | Bị quét, tấn công qua mạng |
| Riêng tư mạng | MAC Wi-Fi ngẫu nhiên, IPv6 địa chỉ tạm, **DNS mã hóa** (DNS-over-TLS) | Bị theo dõi trên Wi-Fi công cộng, giả mạo DNS |
| Dịch vụ dev | Docker và MariaDB chỉ nghe ở `127.0.0.1`; SSH server tắt (đã cấu hình an toàn sẵn) | Lộ database/web app đang code ra mạng |
| Core dump | Tắt | Lộ mật khẩu còn trong RAM khi app crash |
| Cập nhật | `update` + `arch-audit` (CVE) + `fwupd` (firmware) | Lỗ hổng đã biết |
| Lab | Kali trong máy ảo, mạng `lab-net` cách ly | Công cụ hack/malware chạm máy thật |
| Secure Boot *(tùy chọn)* | `scripts/secure-boot.sh`: khóa riêng (sbctl) + mật khẩu BIOS | Thay bootloader/kernel bằng bản cài mã độc |

### Lệnh
| Lệnh | Tác dụng |
|---|---|
| `security-check` | Kiểm tra nhanh các lớp bảo vệ, cổng đang mở, CVE |
| `security-check --full` | Thêm quét Lynis: chấm điểm + gợi ý cải thiện |
| `secure-dns off` / `on` | Tạm tắt DNS mã hóa khi Wi-Fi công cộng không hiện trang đăng nhập |
| `bash scripts/harden.sh` | Áp dụng lại toàn bộ cấu hình bảo mật (file nằm trong `system/`) |

### Lưu ý
- **Mật khẩu mã hóa ổ đĩa** là lớp quan trọng nhất: nên dùng một câu dài (4–5 từ ngẫu nhiên). Quên là mất dữ liệu.
- **Wi-Fi trường/công ty bắt đăng ký địa chỉ MAC:** MAC ngẫu nhiên có thể không vào được. Tắt cho riêng mạng đó: `nmcli connection modify "TÊN_WIFI" wifi.cloned-mac-address permanent`.
- **Phân vùng EFI không mã hóa** (máy nào cũng vậy). Bật Secure Boot + mật khẩu BIOS để bảo vệ phần này.
- User thuộc nhóm `docker` có quyền tương đương root. Chỉ chạy image đáng tin cậy.
- Gói AUR được cài tự động (`--skipreview`). Muốn kiểm tra kỹ thì cài tay bằng `paru -S <gói>` để đọc PKGBUILD.
- **Không bao giờ** commit mật khẩu, SSH key, token lên Git.
- Đổi thời gian tự khóa: sửa `system/dms/cli-policy.json` (đơn vị: giây) rồi chạy `bash scripts/harden.sh`.

## Ghi công
- Template Hyprland trong `templates/hypr-dms/` lấy từ [DankMaterialShell / Dux Modular Shell](https://github.com/AvengeMedia/DankMaterialShell) (MIT License).
