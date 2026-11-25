#!/usr/bin/env bash
# =============================================================================
# lib/hardware.sh — Tự nhận diện phần cứng, in ra danh sách gói phù hợp.
# Không hardcode theo máy → chạy được trên mọi laptop/PC.
# =============================================================================

# In ra (mỗi dòng 1 gói) driver/công cụ cần cho máy hiện tại
detect_hardware_packages() {
    local gpu
    gpu="$(lspci -nn 2>/dev/null | grep -iE 'vga|3d|display' || true)"

    # Đồ họa: luôn cần mesa + công cụ kiểm tra tăng tốc video
    echo mesa
    echo libva-utils
    echo vulkan-tools

    if grep -qi intel <<<"$gpu"; then
        echo vulkan-intel
        echo intel-media-driver        # tăng tốc video phần cứng (YouTube, OBS...)
    fi
    if grep -qiE 'amd|ati|radeon' <<<"$gpu"; then
        echo vulkan-radeon
    fi
    if grep -qi nvidia <<<"$gpu"; then
        # Máy hiện tại không có NVIDIA, nhưng repo vẫn chạy được trên máy có
        echo nvidia-open-dkms
        echo nvidia-utils
        echo linux-headers
        echo linux-lts-headers
    fi

    # Laptop (có pin)
    if compgen -G "/sys/class/power_supply/BAT*" >/dev/null; then
        echo acpi
    fi

    # Webcam
    echo v4l-utils
}

# In ra hãng máy (để gợi ý công cụ riêng)
detect_vendor() {
    cat /sys/class/dmi/id/sys_vendor 2>/dev/null || echo "unknown"
}

hardware_summary() {
    local cpu gpu
    cpu="$(grep -m1 'model name' /proc/cpuinfo | cut -d: -f2 | xargs)"
    gpu="$(lspci 2>/dev/null | grep -iE 'vga|3d|display' | cut -d: -f3 | xargs)"
    info "Máy      : $(detect_vendor) $(cat /sys/class/dmi/id/product_name 2>/dev/null || true)"
    info "CPU      : $cpu"
    info "GPU      : ${gpu:-không rõ}"
    info "RAM      : $(free -h | awk '/Mem:/{print $2}')"
    if compgen -G "/sys/class/power_supply/BAT*" >/dev/null; then info "Loại máy : Laptop"; else info "Loại máy : Desktop"; fi
}

vendor_hints() {
    case "$(detect_vendor)" in
        *ASUS*)   warn "Máy ASUS: nếu phím chức năng riêng (fan, Armoury...) không chạy, xem gói 'asusctl' (asus-linux.org)." ;;
        *LENOVO*) info "Máy Lenovo: driver phím chức năng có sẵn trong kernel (thinkpad_acpi / ideapad_laptop)." ;;
        *Dell*|*HP*) info "Máy $(detect_vendor): thử 'fwupdmgr get-devices' để xem có cập nhật BIOS qua fwupd không." ;;
    esac
}
