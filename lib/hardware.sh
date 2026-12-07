#!/usr/bin/env bash
# =============================================================================
# =============================================================================

installation_disks() {
    local source ancestry live_disks disks disk kind removable read_only transport mounts
    source="$(findmnt --first-only --noheadings --raw --evaluate --output SOURCE \
        --mountpoint /run/archiso/bootmnt)" || return 1
    source="${source%%\[*}"
    [[ "$source" == /dev/* ]] || return 1
    ancestry="$(lsblk --inverse --noheadings --paths --raw --output NAME,TYPE -- "$source")" || return 1
    live_disks="$(awk '$2 == "disk" {print $1}' <<<"$ancestry")" || return 1
    [[ -n "$live_disks" ]] || return 1

    disks="$(lsblk --nodeps --noheadings --paths --raw --output NAME,TYPE,RM,RO,TRAN)" || return 1
    while read -r disk kind removable read_only transport; do
        [[ "$kind" == disk && "$removable" == 0 && "$read_only" == 0 && "$transport" != usb ]] || continue
        [[ "$disk" != /dev/loop* && "$disk" != /dev/sr* && "$disk" != /dev/zram* ]] || continue
        if grep -Fxq -- "$disk" <<<"$live_disks"; then
            continue
        fi
        mounts="$(lsblk --noheadings --raw --output MOUNTPOINTS -- "$disk")" || return 1
        [[ "$mounts" =~ [^[:space:]] ]] && continue
        printf '%s\n' "$disk"
    done <<<"$disks"
    return 0
}

detect_hardware_packages() {
    local gpu
    gpu="$(lspci -nn 2>/dev/null | grep -iE 'vga|3d|display' || true)"

    echo mesa
    echo libva-utils
    echo vulkan-tools

    if grep -qi intel <<<"$gpu"; then
        echo vulkan-intel
        echo intel-media-driver
    fi
    if grep -qiE 'amd|ati|radeon' <<<"$gpu"; then
        echo vulkan-radeon
    fi
    if grep -qi nvidia <<<"$gpu"; then
        echo nvidia-open-dkms
        echo nvidia-utils
        echo linux-headers
        echo linux-lts-headers
    fi

    if compgen -G "/sys/class/power_supply/BAT*" >/dev/null; then
        echo acpi
    fi

    # Webcam
    echo v4l-utils
}

detect_vendor() {
    cat /sys/class/dmi/id/sys_vendor 2>/dev/null || echo "unknown"
}

hardware_summary() {
    local cpu gpu
    cpu="$(grep -m1 'model name' /proc/cpuinfo | cut -d: -f2 | xargs)"
    gpu="$(lspci 2>/dev/null | grep -iE 'vga|3d|display' | cut -d: -f3 | xargs)"
    info "Machine  : $(detect_vendor) $(cat /sys/class/dmi/id/product_name 2>/dev/null || true)"
    info "CPU      : $cpu"
    info "GPU      : ${gpu:-unknown}"
    info "RAM      : $(free -h | awk '/Mem:/{print $2}')"
    if compgen -G "/sys/class/power_supply/BAT*" >/dev/null; then info "Type     : Laptop"; else info "Type     : Desktop"; fi
}

vendor_hints() {
    case "$(detect_vendor)" in
        *ASUS*)   warn "ASUS: see asusctl on supported models with vendor-specific controls." ;;
        *LENOVO*) info "Lenovo: the kernel provides thinkpad_acpi and ideapad_laptop support." ;;
        *Dell*|*HP*) info "$(detect_vendor): run fwupdmgr get-devices for firmware support." ;;
    esac
}
