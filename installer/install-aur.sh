#!/usr/bin/env bash
# IbashoOS AUR Helper Bootstrapper (yay-bin) & Safe AUR Profile Installer
# Must be run as root (switches to target non-root user automatically for makepkg).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"

TARGET_USER="${1:-ibasho}"
shift || true
AUR_PKGS=("$@")

[[ $EUID -eq 0 ]] || ib_die "Run install-aur.sh as root."
id "$TARGET_USER" >/dev/null 2>&1 || ib_die "User '$TARGET_USER' does not exist."

# Temporarily grant passwordless pacman/makepkg for target user during automated build
TMP_SUDOERS="/etc/sudoers.d/99-ibasho-aur-tmp"
cleanup() {
    rm -f "$TMP_SUDOERS"
}
trap cleanup EXIT

echo "$TARGET_USER ALL=(ALL:ALL) NOPASSWD: ALL" > "$TMP_SUDOERS"
chmod 440 "$TMP_SUDOERS"

# 1. Install yay-bin if not already present
if ! command -v yay >/dev/null 2>&1; then
    ib_info "Installing yay-bin AUR helper as user '$TARGET_USER'..."
    BUILD_DIR="/tmp/ibasho-yay-build"
    rm -rf "$BUILD_DIR"
    mkdir -p "$BUILD_DIR"
    chown "$TARGET_USER:$TARGET_USER" "$BUILD_DIR"

    sudo -H -u "$TARGET_USER" bash -c "
        set -euo pipefail
        git clone --depth 1 https://aur.archlinux.org/yay-bin.git '$BUILD_DIR/yay-bin'
        cd '$BUILD_DIR/yay-bin'
        makepkg -si --noconfirm --needed
    "
    rm -rf "$BUILD_DIR"
    ib_ok "yay installed successfully."
else
    ib_ok "yay is already installed."
fi

# 2. Install requested AUR packages one-by-one gracefully (so one unavailable AUR pkg never breaks the OS)
if [[ ${#AUR_PKGS[@]} -eq 0 ]]; then
    exit 0
fi

FAILED_PKGS=()
for pkg in "${AUR_PKGS[@]}"; do
    [[ -z "$pkg" ]] && continue
    ib_info "Installing AUR package: $pkg ..."
    if sudo -H -u "$TARGET_USER" yay -S --noconfirm --needed --answerdiff None --answerclean None "$pkg"; then
        ib_ok "Installed AUR package: $pkg"
    else
        ib_warn "Could not install AUR package '$pkg' (skipping so desktop install continues)."
        FAILED_PKGS+=("$pkg")
    fi
done

if [[ ${#FAILED_PKGS[@]} -gt 0 ]]; then
    ib_warn "Some optional AUR packages could not be installed: ${FAILED_PKGS[*]}"
fi
