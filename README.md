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

### Giai đoạn 3 (tùy chọn): máy ảo Kali
```bash
bash ~/arch-setup/scripts/setup-kali-vm.sh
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
scripts/              Script thêm (máy ảo Kali...)
```

## Bảo mật
- **Không bao giờ** commit mật khẩu, SSH key, token (`.gitignore` đã chặn sẵn một số loại file).
- Tài khoản `root` bị khóa, quản trị bằng `sudo`.
- Firewall `ufw`: chặn mọi kết nối **vào**, cho phép kết nối **ra**.
- User thuộc nhóm `docker`: có quyền tương đương root qua Docker. Tiện cho học tập, nhưng chỉ chạy image đáng tin cậy.
- Gói AUR được cài với `--skipreview` để tự động. Muốn kiểm tra kỹ thì cài tay bằng `paru -S <gói>` để đọc PKGBUILD.

## Ghi công
- Template Hyprland trong `templates/hypr-dms/` lấy từ [DankMaterialShell / Dux Modular Shell](https://github.com/AvengeMedia/DankMaterialShell) (MIT License).
