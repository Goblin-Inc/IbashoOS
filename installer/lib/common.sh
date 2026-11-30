#!/usr/bin/env bash
# Common helpers for IbashoOS installer

set -euo pipefail

C_SAKURA='\033[38;5;216m'
C_GOLD='\033[38;5;180m'
C_MOSS='\033[38;5;108m'
C_RED='\033[38;5;210m'
C_DIM='\033[38;5;245m'
C_RST='\033[0m'

ib_banner() {
    printf "\n%b  居場所  %s%b\n" "$C_SAKURA" "$1" "$C_RST"
    printf "%b  ──────────────────────────────────────────────────────%b\n" "$C_DIM" "$C_RST"
}

ib_info() {
    printf "%b[ibasho]%b %s\n" "$C_GOLD" "$C_RST" "$*"
}

ib_ok() {
    printf "%b[  ok  ]%b %s\n" "$C_MOSS" "$C_RST" "$*"
}

ib_warn() {
    printf "%b[ warn ]%b %s\n" "$C_RED" "$C_RST" "$*" >&2
}

ib_die() {
    printf "%b[ERROR ]%b %s\n" "$C_RED" "$C_RST" "$*" >&2
    exit 1
}

ib_read_pkg_list() {
    local file="$1"
    [[ -f "$file" ]] || return 0
    sed -e 's/#.*$//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' -e '/^$/d' "$file"
}

ib_enable_multilib() {
    local conf="$1"
    if grep -qE '^\[multilib\]' "$conf"; then
        return 0
    fi
    # Uncomment [multilib] and its following Include line
    sed -i '/^#\[multilib\]/,/^#Include = \/etc\/pacman.d\/mirrorlist/ s/^#//' "$conf"
}
