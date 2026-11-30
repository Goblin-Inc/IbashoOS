#!/usr/bin/env bash
# IbashoOS Stage 3 — Cozy Japanese Hyprland Desktop, Dolphin Fixes & App Profiles
# Idempotent: can be run on an installed base IbashoOS or invoked by the main installer.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"

TARGET_USER="ibasho"
PROFILES="hyprland,apps,dev,gaming"
SKIP_AUR=0
CONFIGS_ONLY=0

usage() {
    cat <<EOF
IbashoOS Desktop & Profile Setup

Usage: $0 [OPTIONS]
  --user <name>         Target user (default: ibasho)
  --profiles <list>     Comma-separated: hyprland,apps,dev,gaming or all (default: hyprland,apps,dev,gaming)
  --skip-aur            Skip AUR packages (faster offline/base tests)
  --configs-only        Only deploy Komorebi configs & services (skip package installation)
  -h, --help            Show help
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --user)         TARGET_USER="$2"; shift 2 ;;
        --profiles)     PROFILES="$2"; shift 2 ;;
        --skip-aur)     SKIP_AUR=1; shift ;;
        --configs-only) CONFIGS_ONLY=1; shift ;;
        -h|--help)      usage; exit 0 ;;
        *)              ib_die "Unknown argument: $1" ;;
    esac
done

[[ $EUID -eq 0 ]] || ib_die "Run setup-desktop.sh as root."
id "$TARGET_USER" >/dev/null 2>&1 || ib_die "User '$TARGET_USER' does not exist."

ib_banner "IbashoOS Desktop & Profiles Setup (Komorebi)"

# 1. Refresh hardware plan via ibasho-hw
mkdir -p /etc/ibasho
if command -v ibasho-hw >/dev/null 2>&1; then
    if [[ ! -f /etc/ibasho/hardware.env ]]; then
        ibasho-hw --emit-env > /etc/ibasho/hardware.env
    fi
fi
# shellcheck source=/dev/null
source /etc/ibasho/hardware.env

# 2. Collect official & AUR package lists
if [[ "$PROFILES" == "all" ]]; then
    PROFILES="hyprland,apps,dev,gaming"
fi

declare -a REPO_PKGS=()
declare -a AUR_PKGS=()

add_list() {
    local file="$1"
    local arr_name="$2"
    while IFS= read -r pkg; do
        [[ -n "$pkg" ]] && eval "${arr_name}+=(\"\$pkg\")"
    done < <(ib_read_pkg_list "$file")
}

IFS=',' read -ra PROF_ARR <<< "$PROFILES"
for p in "${PROF_ARR[@]}"; do
    case "$p" in
        hyprland)
            add_list "$REPO_ROOT/profiles/10-hyprland.list" REPO_PKGS
            ;;
        apps)
            add_list "$REPO_ROOT/profiles/20-apps.list" REPO_PKGS
            add_list "$REPO_ROOT/profiles/20-apps.aur.list" AUR_PKGS
            ;;
        dev)
            add_list "$REPO_ROOT/profiles/30-dev.list" REPO_PKGS
            add_list "$REPO_ROOT/profiles/30-dev.aur.list" AUR_PKGS
            ;;
        gaming)
            add_list "$REPO_ROOT/profiles/40-gaming.list" REPO_PKGS
            add_list "$REPO_ROOT/profiles/40-gaming.aur.list" AUR_PKGS
            ;;
        *)
            ib_die "Unknown desktop profile: '$p'"
            ;;
    esac
done

# Include GPU AUR packages (e.g. nvidia-580xx-dkms on GTX 960 bare metal!)
if [[ -n "${IBASHO_GPU_AUR_PKGS:-}" ]]; then
    for gp in $IBASHO_GPU_AUR_PKGS; do
        AUR_PKGS+=("$gp")
    done
fi

if [[ "$CONFIGS_ONLY" != "1" ]]; then
    # Deduplicate official packages
    if [[ ${#REPO_PKGS[@]} -gt 0 ]]; then
        mapfile -t REPO_PKGS < <(printf "%s\n" "${REPO_PKGS[@]}" | awk '!seen[$0]++')
        ib_info "Installing ${#REPO_PKGS[@]} official packages for profiles: $PROFILES ..."
        ib_enable_multilib /etc/pacman.conf
        pacman -Syu --noconfirm --needed "${REPO_PKGS[@]}"
        ib_ok "Official packages installed."
    fi

    # Add user to gamemode group if created by gaming profile
    if getent group gamemode >/dev/null 2>&1; then
        usermod -aG gamemode "$TARGET_USER"
    fi

    # 3. Install AUR packages (yay-bin + Vesktop, VS Code, Antigravity, ProtonUp-Qt, legacy NVIDIA if needed)
    if [[ "$SKIP_AUR" != "1" && ${#AUR_PKGS[@]} -gt 0 ]]; then
        mapfile -t AUR_PKGS < <(printf "%s\n" "${AUR_PKGS[@]}" | awk '!seen[$0]++')
        bash "$SCRIPT_DIR/install-aur.sh" "$TARGET_USER" "${AUR_PKGS[@]}"
    fi
fi

# 4. Install system-wide assets (wallpapers, Qt6 Komorebi color scheme, helper scripts, greetd)
ib_info "Installing IbashoOS Komorebi system assets..."
mkdir -p /usr/share/backgrounds/ibasho
for wall in "$REPO_ROOT"/configs/hypr/wallpapers/*; do
    [[ -f "$wall" ]] && install -Dm644 "$wall" "/usr/share/backgrounds/ibasho/$(basename "$wall")"
done
install -Dm644 "$REPO_ROOT/configs/qt-gtk/komorebi.conf" \
    /usr/share/qt6ct/colors/komorebi.conf
install -Dm755 "$REPO_ROOT/configs/hypr/ibasho-session" \
    /usr/local/bin/ibasho-session
install -Dm755 "$REPO_ROOT/configs/hypr/ibasho-wallpaper" \
    /usr/local/bin/ibasho-wallpaper
install -Dm755 "$REPO_ROOT/configs/hypr/ibasho-powermenu" \
    /usr/local/bin/ibasho-powermenu
install -Dm755 "$REPO_ROOT/configs/quickshell/ibasho-apps" \
    /usr/local/bin/ibasho-apps
install -Dm755 "$REPO_ROOT/configs/quickshell/ibasho-menu" \
    /usr/local/bin/ibasho-menu
install -Dm755 "$REPO_ROOT/configs/quickshell/ibasho-sysinfo" \
    /usr/local/bin/ibasho-sysinfo
install -Dm755 "$REPO_ROOT/configs/quickshell/ibasho-osd" \
    /usr/local/bin/ibasho-osd
install -Dm755 "$REPO_ROOT/configs/quickshell/ibasho-shell-run" \
    /usr/local/bin/ibasho-shell-run
install -Dm644 "$REPO_ROOT/configs/greetd/config.toml" \
    /etc/greetd/config.toml

# 4b. VM-only per-app wrappers: virtual GPUs (VirtualBox VMSVGA etc.) reject EGL/dmabuf
# buffers from Wayland-native GL apps (wl_surface.attach error). Force software GL for
# those specific apps only (never globally: that would make Firefox/browsers lag).
if [[ "${IBASHO_VM_TYPE:-bare-metal}" != "bare-metal" ]]; then
    ib_info "VM detected (${IBASHO_VM_TYPE}): installing software-GL wrappers for Telegram & Steam..."
    for real_bin in Telegram steam; do
        if [[ -x "/usr/bin/${real_bin}" ]]; then
            cat > "/usr/local/bin/${real_bin}" <<WRAP
#!/bin/sh
# IbashoOS VM wrapper: software GL for virtual GPUs (fixes VMSVGA wl_surface.attach & CEF crashes)
export LIBGL_ALWAYS_SOFTWARE=1
export SDL_VIDEODRIVER="wayland,x11"
exec /usr/bin/${real_bin} "\$@"
WRAP
            chmod 755 "/usr/local/bin/${real_bin}"
        fi
    done
    if [[ -f /usr/share/applications/steam.desktop ]]; then
        mkdir -p /usr/local/share/applications
        sed 's|Exec=/usr/bin/steam|Exec=/usr/local/bin/steam|g' \
            /usr/share/applications/steam.desktop \
            > /usr/local/share/applications/steam.desktop
        chmod 644 /usr/local/share/applications/steam.desktop
    fi
else
    rm -f /usr/local/bin/Telegram /usr/local/bin/steam /usr/local/share/applications/steam.desktop
fi

# 5. Generate hardware-tuned Hyprland Lua + legacy conf profiles (cozy-full / cozy-lite / vm-safe)
HYPR_PROFILE="${IBASHO_HYPR_PROFILE:-cozy-lite}"
HYPR_HW_TMP="/tmp/ibasho-hw.conf"
HYPR_HW_LUA_TMP="/tmp/ibasho_hw.lua"

{
    echo "# Auto-generated by IbashoOS from /etc/ibasho/hardware.env"
    echo "# Stack: ${IBASHO_GPU_STACK:-unknown} | Profile: ${HYPR_PROFILE} | VM: ${IBASHO_VM_TYPE:-bare-metal}"
    echo ""
    if [[ -n "${IBASHO_HYPR_ENV:-}" ]]; then
        IFS=';' read -ra ENV_ITEMS <<< "$IBASHO_HYPR_ENV"
        for item in "${ENV_ITEMS[@]}"; do
            [[ -z "$item" ]] && continue
            key="${item%%=*}"
            val="${item#*=}"
            echo "env = ${key},${val}"
        done
        echo ""
    fi
    if [[ "${IBASHO_VM_TYPE:-bare-metal}" == "virtualbox" ]]; then
        echo "exec-once = VBoxClient-all"
        echo ""
    fi
    if [[ -f "$REPO_ROOT/configs/hypr/profiles/${HYPR_PROFILE}.conf" ]]; then
        cat "$REPO_ROOT/configs/hypr/profiles/${HYPR_PROFILE}.conf"
    fi
} > "$HYPR_HW_TMP"

{
    echo "-- Auto-generated by IbashoOS from /etc/ibasho/hardware.env"
    echo "-- Stack: ${IBASHO_GPU_STACK:-unknown} | Profile: ${HYPR_PROFILE} | VM: ${IBASHO_VM_TYPE:-bare-metal}"
    echo ""
    if [[ -n "${IBASHO_HYPR_ENV:-}" ]]; then
        IFS=';' read -ra ENV_ITEMS <<< "$IBASHO_HYPR_ENV"
        for item in "${ENV_ITEMS[@]}"; do
            [[ -z "$item" ]] && continue
            key="${item%%=*}"
            val="${item#*=}"
            echo "hl.env(\"${key}\", \"${val}\")"
        done
        echo ""
    fi
    if [[ "${IBASHO_VM_TYPE:-bare-metal}" == "virtualbox" ]]; then
        echo 'hl.on("hyprland.start", function() hl.exec_cmd("VBoxClient-all") end)'
        echo ""
    fi
    case "$HYPR_PROFILE" in
        vm-safe)
            cat <<'LUA'
-- VM profile: disable software-rendered animations for instant snappy responsiveness
hl.config({
    cursor = {
        no_hardware_cursors = true,
    },
    animations = {
        enabled = false,
    },
    decoration = {
        rounding = 10,
        shadow = { enabled = false },
        blur   = { enabled = false },
    },
})
LUA
            ;;
        cozy-full)
            cat <<'LUA'
hl.config({
    decoration = {
        rounding         = 10,
        active_opacity   = 1.0,
        inactive_opacity = 0.96,
        shadow = {
            enabled      = true,
            range        = 14,
            render_power = 3,
            color        = 0xaa101018,
        },
        blur = {
            enabled  = true,
            size     = 5,
            passes   = 2,
            vibrancy = 0.14,
        },
    },
})
LUA
            ;;
        *)
            cat <<'LUA'
-- cozy-lite (<= 2 GB VRAM, e.g. GTX 960 2GB)
hl.config({
    decoration = {
        rounding         = 10,
        active_opacity   = 1.0,
        inactive_opacity = 0.98,
        shadow = { enabled = false },
        blur   = { enabled = false },
    },
})
LUA
            ;;
    esac
} > "$HYPR_HW_LUA_TMP"

# 6. Deploy user configs to both /home/$TARGET_USER and /etc/skel
deploy_user_configs() {
    local home_dir="$1"
    local owner="$2"

    mkdir -p \
        "$home_dir/.config/hypr" \
        "$home_dir/.config/quickshell" \
        "$home_dir/.config/systemd/user" \
        "$home_dir/.config/waybar" \
        "$home_dir/.config/fuzzel" \
        "$home_dir/.config/mako" \
        "$home_dir/.config/foot" \
        "$home_dir/.config/fish" \
        "$home_dir/.config/fastfetch" \
        "$home_dir/.config/gtk-3.0" \
        "$home_dir/.config/gtk-4.0" \
        "$home_dir/.config/qt6ct" \
        "$home_dir/Pictures/Screenshots"

    install -m644 "$REPO_ROOT/configs/hypr/hyprland.lua"     "$home_dir/.config/hypr/hyprland.lua"
    install -m644 "$HYPR_HW_LUA_TMP"                          "$home_dir/.config/hypr/ibasho_hw.lua"
    install -m644 "$REPO_ROOT/configs/hypr/hyprland.conf"    "$home_dir/.config/hypr/hyprland.conf"
    install -m644 "$REPO_ROOT/configs/hypr/ibasho-theme.conf" "$home_dir/.config/hypr/ibasho-theme.conf"
    install -m644 "$HYPR_HW_TMP"                              "$home_dir/.config/hypr/ibasho-hw.conf"
    install -m644 "$REPO_ROOT/configs/hypr/hyprpaper.conf"    "$home_dir/.config/hypr/hyprpaper.conf"
    install -m644 "$REPO_ROOT/configs/hypr/hyprlock.conf"     "$home_dir/.config/hypr/hyprlock.conf"
    install -m644 "$REPO_ROOT/configs/hypr/hypridle.conf"     "$home_dir/.config/hypr/hypridle.conf"

    install -m644 "$REPO_ROOT/configs/quickshell/shell.qml"   "$home_dir/.config/quickshell/shell.qml"
    install -m644 "$REPO_ROOT/configs/systemd-user/ibasho-shell.service" "$home_dir/.config/systemd/user/ibasho-shell.service"
    install -m644 "$REPO_ROOT/configs/waybar/config.jsonc"    "$home_dir/.config/waybar/config.jsonc"
    install -m644 "$REPO_ROOT/configs/waybar/style.css"       "$home_dir/.config/waybar/style.css"

    install -m644 "$REPO_ROOT/configs/fuzzel/fuzzel.ini"      "$home_dir/.config/fuzzel/fuzzel.ini"
    install -m644 "$REPO_ROOT/configs/mako/config"            "$home_dir/.config/mako/config"
    install -m644 "$REPO_ROOT/configs/foot/foot.ini"          "$home_dir/.config/foot/foot.ini"
    install -m644 "$REPO_ROOT/configs/fish/config.fish"       "$home_dir/.config/fish/config.fish"
    install -m644 "$REPO_ROOT/configs/fastfetch/config.jsonc" "$home_dir/.config/fastfetch/config.jsonc"
    install -m644 "$REPO_ROOT/configs/fastfetch/ibasho-logo.txt" "$home_dir/.config/fastfetch/ibasho-logo.txt"

    # GTK 3/4, Qt6ct & Dolphin fixes
    install -m644 "$REPO_ROOT/configs/qt-gtk/gtk-settings.ini" "$home_dir/.config/gtk-3.0/settings.ini"
    install -m644 "$REPO_ROOT/configs/qt-gtk/gtk-settings.ini" "$home_dir/.config/gtk-4.0/settings.ini"
    install -m644 "$REPO_ROOT/configs/qt-gtk/qt6ct.conf"       "$home_dir/.config/qt6ct/qt6ct.conf"
    install -m644 "$REPO_ROOT/configs/dolphin/kdeglobals"      "$home_dir/.config/kdeglobals"
    install -m644 "$REPO_ROOT/configs/dolphin/dolphinrc"       "$home_dir/.config/dolphinrc"

    if [[ -n "$owner" ]]; then
        chown -R "$owner:$owner" "$home_dir/.config" "$home_dir/Pictures"
    fi
}

ib_info "Deploying Komorebi configs to /home/$TARGET_USER and /etc/skel..."
deploy_user_configs "/home/$TARGET_USER" "$TARGET_USER"
deploy_user_configs "/etc/skel" ""
rm -f "$HYPR_HW_TMP" "$HYPR_HW_LUA_TMP"

# 7. Fix Dolphin "Open With" file associations cache (kbuildsycoca6)
if command -v kbuildsycoca6 >/dev/null 2>&1; then
    ib_info "Rebuilding KDE/Dolphin XDG menu cache (kbuildsycoca6)..."
    sudo -H -u "$TARGET_USER" XDG_MENU_PREFIX=arch- kbuildsycoca6 --noincremental </dev/null >/dev/null 2>&1 || true
fi

# 8. Configure GTK dark preference via gsettings if available
if command -v gsettings >/dev/null 2>&1; then
    sudo -H -u "$TARGET_USER" dbus-run-session -- sh -c "
        gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark'
        gsettings set org.gnome.desktop.interface gtk-theme 'adw-gtk3-dark'
        gsettings set org.gnome.desktop.interface icon-theme 'Papirus-Dark'
    " </dev/null >/dev/null 2>&1 || true
fi

# 9. Enable desktop services (greetd, bluetooth)
ib_info "Enabling desktop services..."
if systemctl list-unit-files greetd.service >/dev/null 2>&1; then
    systemctl enable greetd.service
fi
if systemctl list-unit-files bluetooth.service >/dev/null 2>&1; then
    systemctl enable bluetooth.service || true
fi
if systemctl list-unit-files power-profiles-daemon.service >/dev/null 2>&1; then
    systemctl enable power-profiles-daemon.service || true
fi

ib_banner "IbashoOS Komorebi Desktop Ready!"
ib_ok "Hyprland profile '$HYPR_PROFILE' deployed for user '$TARGET_USER'."
ib_info "Run 'sudo systemctl start greetd' or reboot to enter the IbashoOS desktop!"
