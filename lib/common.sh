#!/usr/bin/env bash
# =============================================================================
# lib/common.sh — Các hàm dùng chung cho install.sh và post-install.sh
# File này KHÔNG chạy trực tiếp, nó được "source" (nạp) bởi các script khác.
# =============================================================================

# Màu chữ cho terminal (giúp log dễ đọc hơn)
C_RESET=$'\033[0m'; C_RED=$'\033[1;31m'; C_GREEN=$'\033[1;32m'
C_YELLOW=$'\033[1;33m'; C_BLUE=$'\033[1;34m'; C_BOLD=$'\033[1m'

# DRY_RUN=1 nghĩa là chỉ IN RA lệnh sẽ chạy, không thực sự chạy gì.
DRY_RUN="${DRY_RUN:-0}"

# ---- In thông báo -----------------------------------------------------------
info()  { printf '%s[*]%s %s\n' "$C_BLUE" "$C_RESET" "$*"; }
ok()    { printf '%s[✓]%s %s\n' "$C_GREEN" "$C_RESET" "$*"; }
warn()  { printf '%s[!]%s %s\n' "$C_YELLOW" "$C_RESET" "$*" >&2; }
err()   { printf '%s[✗]%s %s\n' "$C_RED" "$C_RESET" "$*" >&2; }
die()   { err "$*"; exit 1; }
step()  { printf '\n%s==> %s%s\n' "$C_BOLD" "$*" "$C_RESET"; }

# ---- Chạy lệnh (tôn trọng chế độ dry-run) -----------------------------------
# Dùng: run lệnh tham_số...
run() {
    if [[ "$DRY_RUN" == "1" ]]; then
        printf '%s[dry-run]%s %s\n' "$C_YELLOW" "$C_RESET" "$*"
    else
        "$@"
    fi
}

# Giống run nhưng cho lệnh có pipe/redirect, truyền vào dưới dạng chuỗi.
# Dùng: run_sh 'echo abc > /etc/file'
run_sh() {
    if [[ "$DRY_RUN" == "1" ]]; then
        printf '%s[dry-run]%s %s\n' "$C_YELLOW" "$C_RESET" "$1"
    else
        bash -c "$1"
    fi
}

# Ghi nội dung vào file (tôn trọng dry-run). Nội dung lấy từ stdin.
# Dùng: write_file /đường/dẫn <<'EOF' ... EOF
write_file() {
    local dest="$1" content
    content="$(cat)"
    if [[ "$DRY_RUN" == "1" ]]; then
        printf '%s[dry-run]%s ghi file %s:\n%s\n' "$C_YELLOW" "$C_RESET" "$dest" "$content"
    else
        mkdir -p "$(dirname "$dest")"
        printf '%s\n' "$content" > "$dest"
    fi
}

# ---- Hỏi người dùng ---------------------------------------------------------
# ask_yn "Câu hỏi" [Y|N]  → trả về 0 (có) hoặc 1 (không)
ask_yn() {
    local prompt="$1" default="${2:-Y}" reply hint
    if [[ "${ASSUME_YES:-0}" == "1" ]]; then return 0; fi
    [[ "$default" == "Y" ]] && hint="[Y/n]" || hint="[y/N]"
    while true; do
        read -r -p "$prompt $hint " reply
        reply="${reply:-$default}"
        case "${reply,,}" in
            y|yes|c|co|có) return 0 ;;
            n|no|k|khong|không) return 1 ;;
            *) echo "Hãy trả lời y hoặc n." ;;
        esac
    done
}

# ask_text "Câu hỏi" "giá_trị_mặc_định" → in ra câu trả lời
ask_text() {
    local prompt="$1" default="${2:-}" reply
    if [[ -n "$default" ]]; then
        read -r -p "$prompt [$default]: " reply
        printf '%s' "${reply:-$default}"
    else
        while [[ -z "${reply:-}" ]]; do read -r -p "$prompt: " reply; done
        printf '%s' "$reply"
    fi
}

# ask_secret "Câu hỏi" → hỏi mật khẩu 2 lần, không hiện ra màn hình
ask_secret() {
    local prompt="$1" a b
    while true; do
        read -r -s -p "$prompt: " a; echo >&2
        read -r -s -p "Nhập lại để xác nhận: " b; echo >&2
        if [[ -z "$a" ]]; then echo "Không được để trống." >&2
        elif [[ "$a" != "$b" ]]; then echo "Hai lần nhập không khớp, thử lại." >&2
        else printf '%s' "$a"; return 0
        fi
    done
}

# ---- Tiện ích ---------------------------------------------------------------
# Đọc file danh sách gói: bỏ dòng trống và chú thích (# ...)
read_pkg_list() {
    sed -e 's/#.*//' -e 's/[[:space:]]\+$//' -e '/^[[:space:]]*$/d' "$1" | awk '{print $1}'
}

has_internet() { ping -c1 -W3 archlinux.org >/dev/null 2>&1 || ping -c1 -W3 1.1.1.1 >/dev/null 2>&1; }

# Ghi toàn bộ output ra file log (vẫn hiện trên màn hình)
start_logging() {
    local logfile="$1"
    exec > >(tee -a "$logfile") 2>&1
    info "Đang ghi log vào: $logfile"
}
