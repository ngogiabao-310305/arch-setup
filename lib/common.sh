#!/usr/bin/env bash
# =============================================================================
# =============================================================================

C_RESET=$'\033[0m'; C_RED=$'\033[1;31m'; C_GREEN=$'\033[1;32m'
C_YELLOW=$'\033[1;33m'; C_BLUE=$'\033[1;34m'; C_BOLD=$'\033[1m'

DRY_RUN="${DRY_RUN:-0}"

info()  { printf '%s[*]%s %s\n' "$C_BLUE" "$C_RESET" "$*"; }
ok()    { printf '%s[✓]%s %s\n' "$C_GREEN" "$C_RESET" "$*"; }
warn()  { printf '%s[!]%s %s\n' "$C_YELLOW" "$C_RESET" "$*" >&2; }
err()   { printf '%s[✗]%s %s\n' "$C_RED" "$C_RESET" "$*" >&2; }
die()   { err "$*"; exit 1; }
step()  { printf '\n%s==> %s%s\n' "$C_BOLD" "$*" "$C_RESET"; }

run() {
    if [[ "$DRY_RUN" == "1" ]]; then
        printf '%s[dry-run]%s %s\n' "$C_YELLOW" "$C_RESET" "$*"
    else
        "$@"
    fi
}

run_sh() {
    if [[ "$DRY_RUN" == "1" ]]; then
        printf '%s[dry-run]%s %s\n' "$C_YELLOW" "$C_RESET" "$1"
    else
        bash -c "$1"
    fi
}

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

ask_yn() {
    local prompt="$1" default="${2:-Y}" reply hint
    if [[ "${ASSUME_YES:-0}" == "1" ]]; then return 0; fi
    [[ "$default" == "Y" ]] && hint="[Y/n]" || hint="[y/N]"
    while true; do
        read -r -p "$prompt $hint " reply
        reply="${reply:-$default}"
        case "${reply,,}" in
            y|yes) return 0 ;;
            n|no) return 1 ;;
            *) echo "Enter y or n." ;;
        esac
    done
}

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

ask_secret() {
    local prompt="$1" a b
    while true; do
        read -r -s -p "$prompt: " a; echo >&2
        read -r -s -p "Repeat to confirm: " b; echo >&2
        if [[ -z "$a" ]]; then echo "The password cannot be empty." >&2
        elif [[ "$a" != "$b" ]]; then echo "The passwords differ. Try again." >&2
        else printf '%s' "$a"; return 0
        fi
    done
}

read_pkg_list() {
    sed -e 's/#.*//' -e 's/[[:space:]]\+$//' -e '/^[[:space:]]*$/d' "$1" | awk '{print $1}'
}

has_internet() { ping -c1 -W3 archlinux.org >/dev/null 2>&1 || ping -c1 -W3 1.1.1.1 >/dev/null 2>&1; }

start_logging() {
    local logfile="$1"
    exec > >(tee -a "$logfile") 2>&1
    info "Logging to: $logfile"
}
