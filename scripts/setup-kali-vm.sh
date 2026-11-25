#!/usr/bin/env bash
# =============================================================================
# setup-kali-vm.sh — Tạo máy ảo Kali Linux để học bảo mật
#
# Chạy SAU post-install.sh và sau khi đã khởi động lại (để nhóm libvirt có hiệu lực):
#     bash ~/arch-setup/scripts/setup-kali-vm.sh
#
# Script sẽ:
#   1. Tải image Kali dựng sẵn cho QEMU từ cdimage.kali.org (bản mới nhất)
#   2. KIỂM TRA SHA256 với file checksum chính thức (sai → dừng, xóa file)
#   3. Tạo 2 mạng ảo: "default" (NAT, có Internet) và "lab-net" (CÁCH LY hoàn toàn)
#   4. Tạo máy ảo "kali" (4 GB RAM, 4 CPU) + snapshot "sach" để khôi phục khi cần
#
# Đăng nhập Kali lần đầu: user "kali", mật khẩu "kali" → ĐỔI NGAY bằng lệnh passwd
# =============================================================================
set -Eeuo pipefail
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../lib/common.sh
source "$REPO_DIR/lib/common.sh"

KALI_BASE="https://cdimage.kali.org/current"
IMG_DIR="/var/lib/libvirt/images"
VM_NAME="kali"
VM_RAM_MB=4096
VM_CPUS=4
export LIBVIRT_DEFAULT_URI="qemu:///system"

[[ $EUID -ne 0 ]] || die "Chạy bằng user thường (không dùng sudo trước script)."
command -v virt-install >/dev/null || die "Chưa cài virt-install. Chạy post-install.sh (nhóm Mạng & bảo mật) trước."
id -nG | grep -qw libvirt || die "User chưa thuộc nhóm libvirt có hiệu lực. Hãy khởi động lại máy rồi chạy lại."
sudo systemctl start libvirtd.socket virtlogd.socket 2>/dev/null || true

if virsh dominfo "$VM_NAME" >/dev/null 2>&1; then
    die "Máy ảo '$VM_NAME' đã tồn tại. Mở bằng virt-manager."
fi

# -----------------------------------------------------------------------------
step "1/4 Tìm bản Kali mới nhất"
# -----------------------------------------------------------------------------
sums="$(curl -fsSL "$KALI_BASE/SHA256SUMS")" || die "Không tải được danh sách checksum từ $KALI_BASE"
line="$(grep -E 'kali-linux-[0-9.]+[a-z]?-qemu-amd64\.7z$' <<<"$sums" | head -n1)"
[[ -n "$line" ]] || die "Không tìm thấy image QEMU trong $KALI_BASE"
expected_sha="${line%% *}"
archive="${line##* }"; archive="${archive#\*}"
info "Bản mới nhất: $archive"

# -----------------------------------------------------------------------------
step "2/4 Tải về và kiểm tra checksum"
# -----------------------------------------------------------------------------
tmp="$HOME/Downloads/kali-vm"; mkdir -p "$tmp"
if [[ ! -f "$tmp/$archive" ]]; then
    curl -fL --progress-bar -o "$tmp/$archive.part" "$KALI_BASE/$archive"
    mv "$tmp/$archive.part" "$tmp/$archive"
fi
actual_sha="$(sha256sum "$tmp/$archive" | cut -d' ' -f1)"
if [[ "$actual_sha" != "$expected_sha" ]]; then
    rm -f "$tmp/$archive"
    die "SHA256 KHÔNG KHỚP! File có thể bị hỏng hoặc bị sửa đổi → đã xóa. Hãy thử lại."
fi
ok "SHA256 khớp với checksum chính thức của Kali"

info "Giải nén (mất vài phút)..."
7z x -y -o"$tmp" "$tmp/$archive" >/dev/null
qcow="$(find "$tmp" -name '*.qcow2' | head -n1)"
[[ -n "$qcow" ]] || die "Không tìm thấy file .qcow2 sau khi giải nén."
sudo mv "$qcow" "$IMG_DIR/$VM_NAME.qcow2"
sudo qemu-img resize "$IMG_DIR/$VM_NAME.qcow2" 80G >/dev/null
rm -f "$tmp/$archive"; rmdir "$tmp" 2>/dev/null || true
ok "Ổ ảo: $IMG_DIR/$VM_NAME.qcow2 (tối đa 80 GB, chỉ tốn dung lượng thật theo dữ liệu)"

# -----------------------------------------------------------------------------
step "3/4 Tạo mạng ảo"
# -----------------------------------------------------------------------------
if ! virsh net-info default >/dev/null 2>&1; then
    virsh net-define /usr/share/libvirt/networks/default.xml >/dev/null
fi
virsh net-autostart default >/dev/null
virsh net-start default >/dev/null 2>&1 || true
ok "Mạng 'default' (NAT): Kali vào Internet, cập nhật, kết nối VPN lab"

if ! virsh net-info lab-net >/dev/null 2>&1; then
    netxml="$(mktemp)"
    cat > "$netxml" <<'XML'
<network>
  <name>lab-net</name>
  <!-- Không có thẻ <forward> → mạng CÁCH LY: không ra Internet, không chạm mạng thật -->
  <bridge name="virbr-lab" stp="on" delay="0"/>
  <ip address="10.10.10.1" netmask="255.255.255.0">
    <dhcp>
      <range start="10.10.10.100" end="10.10.10.200"/>
    </dhcp>
  </ip>
</network>
XML
    virsh net-define "$netxml" >/dev/null; rm -f "$netxml"
fi
virsh net-autostart lab-net >/dev/null
virsh net-start lab-net >/dev/null 2>&1 || true
ok "Mạng 'lab-net' (cách ly, 10.10.10.0/24): cho các máy mục tiêu bạn tự dựng"

# -----------------------------------------------------------------------------
step "4/4 Tạo máy ảo"
# -----------------------------------------------------------------------------
virt-install \
    --name "$VM_NAME" \
    --memory "$VM_RAM_MB" \
    --vcpus "$VM_CPUS" \
    --cpu host-passthrough \
    --osinfo debian12 \
    --disk "path=$IMG_DIR/$VM_NAME.qcow2,format=qcow2,bus=virtio" \
    --network network=default,model=virtio \
    --network network=lab-net,model=virtio \
    --graphics spice \
    --video virtio \
    --channel spicevmc \
    --import \
    --noautoconsole

info "Đợi máy ảo khởi động lần đầu..."
sleep 15
virsh shutdown "$VM_NAME" >/dev/null 2>&1 || true
for _ in $(seq 1 60); do
    [[ "$(virsh domstate "$VM_NAME")" == "shut off" ]] && break
    sleep 2
done
virsh destroy "$VM_NAME" >/dev/null 2>&1 || true
virsh snapshot-create-as "$VM_NAME" sach "Trạng thái sạch ban đầu" >/dev/null
ok "Đã tạo snapshot 'sach' — làm hỏng gì thì khôi phục trong virt-manager"

cat <<EOF

${C_GREEN}${C_BOLD}Máy ảo Kali đã sẵn sàng!${C_RESET}
  • Mở: virt-manager → kích đúp "kali"
  • Đăng nhập: kali / kali  →  ĐỔI MẬT KHẨU NGAY: passwd
  • Cập nhật Kali: sudo apt update && sudo apt full-upgrade
  • Khôi phục trạng thái sạch: virt-manager → View → Snapshots → "sach"
EOF
