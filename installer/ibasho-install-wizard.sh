#!/usr/bin/env bash
# Interactive TUI wizard for installing IbashoOS from the Live ISO (USB or VM)
set -euo pipefail

REPO_ROOT="/opt/ibasho-os"
# shellcheck source=lib/common.sh
source "$REPO_ROOT/installer/lib/common.sh"
# shellcheck source=lib/disk.sh
source "$REPO_ROOT/installer/lib/disk.sh"

trap 'echo ""; ib_warn "Installation wizard cancelled by user. No changes were made."; exit 130' INT TERM

[[ $EUID -eq 0 ]] || ib_die "Run 'ibasho-install' as root."

ib_banner "IbashoOS (Komorebi) Interactive Installer"

# 1. Hardware preview
ibasho-hw --scan
eval "$(ibasho-hw --emit-env)"

# 2. NVIDIA driver choice when Maxwell/Pascal detected
NVIDIA_MODE="auto"
if [[ "${IBASHO_BLOCK_NVIDIA_OPEN:-0}" == "1" ]]; then
    echo ""
    ib_info "NVIDIA Maxwell/Pascal GPU detected (${IBASHO_GPU_PCI_ID}) — nvidia-open is BLOCKED."
    echo "  1) Gaming Legacy 580xx (nvidia-580xx-dkms + linux-lts: full GPU clocks & FPS)"
    echo "  2) Pure Open-Source    (nouveau + NVK: zero proprietary blobs, ultra-stable)"
    while true; do
        read -r -p "NVIDIA mode [1/2] (default 1): " NV_CHOICE
        case "${NV_CHOICE:-1}" in
            1) NVIDIA_MODE="legacy"; break ;;
            2) NVIDIA_MODE="open"; break ;;
            *) ib_warn "Please enter 1 or 2." ;;
        esac
    done
fi

# 3. Profiles (chosen before disk selection so exact 20 GiB vs 10 GiB space guards apply)
echo ""
echo "Select software profiles:"
echo "  1) Full IbashoOS (base + Hyprland/QuickShell + apps + dev + gaming) [Recommended, >= 20 GiB]"
echo "  2) Desktop only  (base + Hyprland/QuickShell + apps) [>= 20 GiB]"
echo "  3) Minimal base  (base CLI + Fish + Foot + GRUB + zram + ufw) [>= 10 GiB]"
while true; do
    read -r -p "Profiles [1/2/3] (default 1): " PROF_CHOICE
    case "${PROF_CHOICE:-1}" in
        1) PROFILES="all"; break ;;
        2) PROFILES="base,hyprland,apps"; break ;;
        3) PROFILES="base"; break ;;
        *) ib_warn "Please enter 1, 2, or 3." ;;
    esac
done

# 3b. AUR applications toggle (when desktop/apps profiles selected)
AUR_FLAG="--with-aur"
if [[ "$PROFILES" != "base" ]]; then
    echo ""
    read -r -p "Install AUR apps during setup (yay, VS Code, Antigravity, Vesktop, ProtonUp-Qt)? [Y/n]: " AUR_CHOICE
    if [[ "$AUR_CHOICE" =~ ^[Nn]$ ]]; then
        AUR_FLAG="--no-aur"
    fi
fi

# 4. Smart disk & partition selection (with [WINDOWS — PROTECTED] & exact space guards)
DISK_ARGS=()
IB_SELECTED_DISK=""
IB_SELECTED_ROOT=""
IB_SELECTED_EFI=""

while true; do
    echo ""
    echo "Select installation mode:"
    echo "  1) Dual-boot SAFE mode (format ONLY chosen Linux partition, keep Windows & EFI intact)"
    echo "  2) Full disk install   (wipe a dedicated disk or VM disk with GPT: 512M EFI + ext4)"
    read -r -p "Choice [1/2] (default 1): " MODE_CHOICE
    MODE_CHOICE="${MODE_CHOICE:-1}"

    if [[ "$MODE_CHOICE" == "2" ]]; then
        if ib_select_whole_disk "$PROFILES"; then
            DISK_ARGS=(--auto-wipe-disk "$IB_SELECTED_DISK")
            break
        fi
    elif [[ "$MODE_CHOICE" == "1" ]]; then
        if ib_select_dualboot_partitions "$PROFILES"; then
            DISK_ARGS=(--existing-root "$IB_SELECTED_ROOT" --efi "$IB_SELECTED_EFI")
            break
        fi
    else
        ib_warn "Please enter 1 or 2."
    fi
done

# 4b. Optional extra data HDDs / NTFS partitions (safe UUID + nofail in /etc/fstab)
declare -a IB_EXTRA_MOUNTS=()
ib_select_extra_mounts "$IB_SELECTED_ROOT" "$IB_SELECTED_EFI" "$IB_SELECTED_DISK"
EXTRA_MOUNT_ARGS=()
for em in "${IB_EXTRA_MOUNTS[@]}"; do
    EXTRA_MOUNT_ARGS+=(--extra-mount "$em")
done

# 5. Desktop login & keyboard layout toggle
LOGIN_FLAG="--tuigreet"
KB_TOGGLE="grp:alt_shift_toggle"
if [[ "$PROFILES" != "base" ]]; then
    echo ""
    echo "Select login experience:"
    echo "  1) Login screen (tuigreet) [Recommended]"
    echo "  2) Auto-login directly into Hyprland"
    while true; do
        read -r -p "Login mode [1/2] (default 1): " LOGIN_CHOICE
        case "${LOGIN_CHOICE:-1}" in
            1) LOGIN_FLAG="--tuigreet"; break ;;
            2) LOGIN_FLAG="--autologin"; break ;;
            *) ib_warn "Please enter 1 or 2." ;;
        esac
    done

    echo ""
    echo "Select EN/RU keyboard layout switch hotkey:"
    echo "  1) Alt + Shift (default)"
    echo "  2) CapsLock"
    echo "  3) Super + Space (launcher remains on Super + D)"
    while true; do
        read -r -p "Layout toggle [1/2/3] (default 1): " KB_CHOICE
        case "${KB_CHOICE:-1}" in
            1) KB_TOGGLE="grp:alt_shift_toggle"; break ;;
            2) KB_TOGGLE="grp:caps_toggle"; break ;;
            3) KB_TOGGLE="grp:win_space_toggle"; break ;;
            *) ib_warn "Please enter 1, 2, or 3." ;;
        esac
    done
fi

# 6. User & system identity (validated cleanly)
echo ""
while true; do
    read -r -p "Username (default: ibasho): " USERNAME
    USERNAME="${USERNAME:-ibasho}"
    if [[ "$USERNAME" =~ ^[a-z_][a-z0-9_-]{0,31}$ && "$USERNAME" != "root" ]]; then
        break
    fi
    ib_warn "Invalid username '$USERNAME' (use lowercase letters, digits, '-' or '_', not 'root')."
done

while true; do
    read -r -p "Hostname (default: ibasho): " HOSTNAME
    HOSTNAME="${HOSTNAME:-ibasho}"
    if [[ "$HOSTNAME" =~ ^[a-zA-Z0-9][a-zA-Z0-9-]{0,62}$ ]]; then
        break
    fi
    ib_warn "Invalid hostname '$HOSTNAME' (use letters, digits, and '-')."
done

# Convenient numbered + searchable timezone selector
ib_select_timezone() {
    local -a TZ_PRESETS=(
        "Asia/Tashkent"
        "Asia/Yekaterinburg"
        "Asia/Almaty"
        "Europe/Moscow"
        "Europe/Minsk"
        "Europe/Kyiv"
        "Asia/Novosibirsk"
        "Asia/Vladivostok"
        "Europe/Berlin"
        "Europe/London"
        "America/New_York"
        "Asia/Tokyo"
        "UTC"
    )
    local -a TZ_LABELS=(
        "Asia/Tashkent      (UTC+5 — Uzbekistan)"
        "Asia/Yekaterinburg (UTC+5 — Ural)"
        "Asia/Almaty        (UTC+5 — Kazakhstan)"
        "Europe/Moscow      (UTC+3 — Moscow)"
        "Europe/Minsk       (UTC+3 — Minsk)"
        "Europe/Kyiv        (UTC+2 — Kyiv)"
        "Asia/Novosibirsk   (UTC+7 — Siberia)"
        "Asia/Vladivostok   (UTC+10 — Far East)"
        "Europe/Berlin      (UTC+1 — Central Europe)"
        "Europe/London      (UTC+0 — London)"
        "America/New_York   (UTC-5 — US Eastern)"
        "Asia/Tokyo         (UTC+9 — Japan)"
        "UTC                (Coordinated Universal Time)"
    )

    echo ""
    echo "Select timezone:"
    local i
    for ((i = 0; i < ${#TZ_PRESETS[@]}; i++)); do
        printf "  %b[%2d]%b %s\n" "$C_GOLD" "$((i + 1))" "$C_RST" "${TZ_LABELS[$i]}"
    done
    printf "  %b[ s]%b Search any city/region in /usr/share/zoneinfo\n" "$C_GOLD" "$C_RST"

    while true; do
        local tz_in=""
        read -r -p "Timezone [1-${#TZ_PRESETS[@]}, 's' to search, or Region/City] (default 1: Asia/Tashkent): " tz_in
        tz_in="${tz_in:-1}"

        if [[ "$tz_in" =~ ^[0-9]+$ ]] && (( tz_in >= 1 && tz_in <= ${#TZ_PRESETS[@]} )); then
            TIMEZONE="${TZ_PRESETS[$((tz_in - 1))]}"
            ib_ok "Selected timezone: $TIMEZONE"
            return 0
        fi

        if [[ "$tz_in" == "s" || "$tz_in" == "S" ]]; then
            local q=""
            read -r -p "  Search city or region (e.g. samara, baku, bishkek, paris): " q
            q="${q//[[:space:]]/}"
            [[ -n "$q" ]] || continue

            local -a MATCHES=()
            while IFS= read -r z; do
                if [[ -n "$z" ]]; then
                    MATCHES+=("$z")
                fi
            done < <(
                find /usr/share/zoneinfo -maxdepth 3 -type f \
                    ! -path '*/posix/*' ! -path '*/right/*' ! -name '*.tab' ! -name 'leap*' \
                    -printf '%P\n' 2>/dev/null | grep -iF "$q" | sort | head -n 20 || true
            )

            if (( ${#MATCHES[@]} == 0 )); then
                ib_warn "No timezones matched '$q'. Try another city name."
                continue
            fi

            echo ""
            for ((i = 0; i < ${#MATCHES[@]}; i++)); do
                printf "    %b[%2d]%b %s\n" "$C_GOLD" "$((i + 1))" "$C_RST" "${MATCHES[$i]}"
            done
            local mpick=""
            read -r -p "  Pick number [1-${#MATCHES[@]}] (or Enter to go back): " mpick
            if [[ "$mpick" =~ ^[0-9]+$ ]] && (( mpick >= 1 && mpick <= ${#MATCHES[@]} )); then
                TIMEZONE="${MATCHES[$((mpick - 1))]}"
                ib_ok "Selected timezone: $TIMEZONE"
                return 0
            fi
            continue
        fi

        if [[ -f "/usr/share/zoneinfo/$tz_in" ]]; then
            TIMEZONE="$tz_in"
            ib_ok "Selected timezone: $TIMEZONE"
            return 0
        fi
        ib_warn "Invalid timezone '$tz_in'. Enter 1-${#TZ_PRESETS[@]}, 's' to search, or valid Region/City."
    done
}

TIMEZONE="Asia/Tashkent"
ib_select_timezone

echo ""
exec bash "$REPO_ROOT/installer/ibasho-install.sh" \
    "${DISK_ARGS[@]}" \
    "${EXTRA_MOUNT_ARGS[@]}" \
    --user "$USERNAME" \
    --hostname "$HOSTNAME" \
    --timezone "$TIMEZONE" \
    --nvidia-mode "$NVIDIA_MODE" \
    --profiles "$PROFILES" \
    "$AUR_FLAG" \
    "$LOGIN_FLAG" \
    --kb-toggle "$KB_TOGGLE"
