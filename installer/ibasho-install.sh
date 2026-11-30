#!/usr/bin/env bash
# IbashoOS Main Installer — Stage 2
# Supports safe Windows dual-boot (--existing-root + --efi) and clean disk/VM installs (--auto-wipe-disk).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"
# shellcheck source=lib/disk.sh
source "$SCRIPT_DIR/lib/disk.sh"

AUTO_DISK=""
EXISTING_ROOT=""
EXISTING_EFI=""
FORCE_WIPE=0
USERNAME="ibasho"
USER_PASS=""
HOSTNAME="ibasho"
TIMEZONE="Asia/Yekaterinburg"
NVIDIA_MODE="auto"
PROFILES="base"
WITH_AUR=1
AUTOLOGIN=0
KB_TOGGLE="grp:alt_shift_toggle"
SKIP_NET_CHECK=0
ASSUME_YES=0
declare -a EXTRA_MOUNTS=()

IB_INSTALL_DIRTY=0
HW_ENV_TMP=""

ib_cleanup_on_abort() {
    local sig="${1:-ERR}"
    local code="${2:-1}"
    trap - INT TERM EXIT
    echo ""
    if [[ "$sig" == "INT" || "$sig" == "TERM" ]]; then
        ib_warn "Installation cancelled ($sig). Cleaning up safely..."
    else
        ib_warn "Installation stopped due to an error (exit $code). Cleaning up mounts & temp files..."
    fi
    rm -f "$HW_ENV_TMP" /mnt/etc/ibasho/install.vars /mnt/root/.ibasho-vm-pubkey 2>/dev/null || true
    if [[ "$IB_INSTALL_DIRTY" == "1" ]]; then
        ib_unmount_target 2>/dev/null || true
    fi
    if [[ "$sig" == "INT" ]]; then
        exit 130
    elif [[ "$sig" == "TERM" ]]; then
        exit 143
    else
        exit "$code"
    fi
}

trap 'ib_cleanup_on_abort INT 130' INT
trap 'ib_cleanup_on_abort TERM 143' TERM
trap 'rc=$?; if (( rc != 0 )); then ib_cleanup_on_abort ERR "$rc"; fi' EXIT

usage() {
    cat <<EOF
IbashoOS Installer (Komorebi v0.2.0)

Usage:
  $0 --auto-wipe-disk /dev/sda [OPTIONS]
  $0 --existing-root /dev/sdXY --efi /dev/sdXZ [OPTIONS]

Disk options (choose one mode):
  --auto-wipe-disk <disk>   Wipe dedicated disk and create GPT (512M EFI + ext4 root)
  --existing-root <part>    Dual-boot safe mode: format ONLY this Linux partition as ext4
  --efi <part>              Dual-boot safe mode: mount existing FAT32 EFI partition (not formatted)
  --force-wipe              Allow --auto-wipe-disk even if NTFS partitions exist
  --extra-mount <dev:mnt>   Auto-mount extra data drive via UUID+nofail (repeatable, e.g. /dev/sdb1:/mnt/Games)

System options:
  --user <name>             Primary username (default: ibasho)
  --password <pass>         Password for user & root (prompts if omitted)
  --hostname <name>         Hostname (default: ibasho)
  --timezone <tz>           Timezone (default: Asia/Yekaterinburg)
  --nvidia-mode <mode>      auto | legacy | open (passed to ibasho-hw; default: auto)
  --profiles <list>         Comma-separated profiles: base,hyprland,apps,dev,gaming or all (default: base)
  --with-aur                Install profile AUR packages (yay, VS Code, Vesktop, etc.) during setup (default)
  --no-aur                  Skip profile AUR packages during setup (faster install; GPU AUR drivers still built)
  --autologin               Auto-login primary user straight into Hyprland via greetd
  --tuigreet                Use tuigreet login screen (default)
  --kb-toggle <xkb_opt>     EN/RU layout toggle (default: grp:alt_shift_toggle; e.g. grp:caps_toggle)
  --skip-net-check          Skip pre-flight internet connectivity check
  --yes                     Skip interactive confirmation prompt
  -h, --help                Show this help
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --auto-wipe-disk) AUTO_DISK="$2"; shift 2 ;;
        --existing-root)  EXISTING_ROOT="$2"; shift 2 ;;
        --efi)            EXISTING_EFI="$2"; shift 2 ;;
        --force-wipe)     FORCE_WIPE=1; shift ;;
        --extra-mount)    EXTRA_MOUNTS+=("$2"); shift 2 ;;
        --user)           USERNAME="$2"; shift 2 ;;
        --password)       USER_PASS="$2"; shift 2 ;;
        --hostname)       HOSTNAME="$2"; shift 2 ;;
        --timezone)       TIMEZONE="$2"; shift 2 ;;
        --nvidia-mode)    NVIDIA_MODE="$2"; shift 2 ;;
        --profiles)       PROFILES="$2"; shift 2 ;;
        --with-aur)       WITH_AUR=1; shift ;;
        --no-aur)         WITH_AUR=0; shift ;;
        --autologin)      AUTOLOGIN=1; shift ;;
        --tuigreet)       AUTOLOGIN=0; shift ;;
        --kb-toggle)      KB_TOGGLE="$2"; shift 2 ;;
        --skip-net-check) SKIP_NET_CHECK=1; shift ;;
        --yes)            ASSUME_YES=1; shift ;;
        -h|--help)        usage; exit 0 ;;
        *)                ib_die "Unknown argument: $1" ;;
    esac
done

[[ $EUID -eq 0 ]] || ib_die "Run the installer as root."
[[ -d /sys/firmware/efi/efivars ]] || ib_die "UEFI mode required! Boot the ISO in UEFI mode."

# Strict identity & input validation BEFORE any disk or network operations
[[ "$USERNAME" =~ ^[a-z_][a-z0-9_-]{0,31}$ && "$USERNAME" != "root" ]] \
    || ib_die "Invalid username '$USERNAME' (use lowercase letters, digits, '-' or '_', not 'root')."
[[ "$HOSTNAME" =~ ^[a-zA-Z0-9][a-zA-Z0-9-]{0,62}$ ]] \
    || ib_die "Invalid hostname '$HOSTNAME' (use letters, digits, and '-')."
[[ -f "/usr/share/zoneinfo/$TIMEZONE" ]] \
    || ib_die "Unknown timezone '$TIMEZONE' (not found under /usr/share/zoneinfo/)."
[[ "$KB_TOGGLE" =~ ^grp:[a-z0-9_]+$ ]] \
    || ib_die "Invalid --kb-toggle '$KB_TOGGLE' (expected e.g. grp:alt_shift_toggle, grp:caps_toggle, grp:win_space_toggle)."

if (( ${#EXTRA_MOUNTS[@]} > 0 )); then
    for em in "${EXTRA_MOUNTS[@]}"; do
        [[ "$em" == *:* ]] || ib_die "Invalid --extra-mount '$em' (expected /dev/sdXY:/mnt/Name)."
        em_dev="${em%%:*}"
        em_mnt="${em#*:}"
        [[ -b "$em_dev" ]] || ib_die "Extra mount device '$em_dev' does not exist."
        [[ "$em_mnt" == /* && "$em_mnt" != "/" && "$em_mnt" != "/boot"* ]] \
            || ib_die "Invalid extra mountpoint '$em_mnt' for '$em_dev'."
    done
fi

if [[ -n "$AUTO_DISK" && -n "$EXISTING_ROOT" ]]; then
    ib_die "Choose either --auto-wipe-disk OR --existing-root/--efi, not both."
fi
if [[ -z "$AUTO_DISK" && ( -z "$EXISTING_ROOT" || -z "$EXISTING_EFI" ) ]]; then
    usage
    ib_die "You must specify either --auto-wipe-disk <disk> or both --existing-root and --efi."
fi

ib_banner "IbashoOS (Komorebi) Installer"

# 0. Pre-flight internet connectivity check BEFORE touching any disk
if [[ "$SKIP_NET_CHECK" != "1" ]]; then
    ib_info "Checking internet connectivity (required for pacstrap)..."
    if curl -fsS --max-time 8 -o /dev/null https://archlinux.org 2>/dev/null || \
       ping -c 1 -W 4 1.1.1.1 >/dev/null 2>&1; then
        ib_ok "Internet connection verified."
    else
        ib_die "No internet connection detected! Connect to Wi-Fi (top bar Control Center or 'nmcli device wifi connect ...') and re-run."
    fi
fi

# 1. Sync clock
ib_info "Synchronizing system clock..."
timedatectl set-ntp true || true

# 2. Resolve ibasho-hw and ibasho-ctl binaries (prefer prebuilt LiveCD binaries before compiling)
HW_BIN=""
CTL_BIN=""
if [[ -x /usr/local/bin/ibasho-hw ]]; then
    HW_BIN="/usr/local/bin/ibasho-hw"
elif [[ -x "$REPO_ROOT/tools/ibasho-hw/ibasho-hw" ]]; then
    HW_BIN="$REPO_ROOT/tools/ibasho-hw/ibasho-hw"
elif command -v ibasho-hw >/dev/null 2>&1; then
    HW_BIN="$(command -v ibasho-hw)"
else
    ib_info "Compiling ibasho-hw hardware detector..."
    make -C "$REPO_ROOT/tools/ibasho-hw" all
    HW_BIN="$REPO_ROOT/tools/ibasho-hw/ibasho-hw"
fi

if [[ -x /usr/local/bin/ibasho-ctl ]]; then
    CTL_BIN="/usr/local/bin/ibasho-ctl"
elif [[ -x "$REPO_ROOT/tools/ibasho-ctl/ibasho-ctl" ]]; then
    CTL_BIN="$REPO_ROOT/tools/ibasho-ctl/ibasho-ctl"
elif command -v ibasho-ctl >/dev/null 2>&1; then
    CTL_BIN="$(command -v ibasho-ctl)"
else
    ib_info "Compiling ibasho-ctl management CLI..."
    make -C "$REPO_ROOT/tools/ibasho-ctl" all
    CTL_BIN="$REPO_ROOT/tools/ibasho-ctl/ibasho-ctl"
fi

# 3. Probe hardware & generate driver plan
ib_info "Running ibasho-hw (--nvidia-mode $NVIDIA_MODE)..."
"$HW_BIN" --nvidia-mode "$NVIDIA_MODE" --scan
HW_ENV_TMP="/tmp/ibasho-hw.env"
"$HW_BIN" --nvidia-mode "$NVIDIA_MODE" --emit-env > "$HW_ENV_TMP"
# shellcheck disable=SC1090
source "$HW_ENV_TMP"

# 4. Resolve package list from selected profiles
if [[ "$PROFILES" == "all" ]]; then
    PROFILES="base,hyprland,apps,dev,gaming"
fi

declare -a PKGS=()
declare -a AUR_PKGS=()
add_profile_file() {
    local f="$1"
    while IFS= read -r pkg; do
        if [[ -n "$pkg" ]]; then
            PKGS+=("$pkg")
        fi
    done < <(ib_read_pkg_list "$f")
}
add_aur_profile_file() {
    local f="$1"
    [[ -f "$f" ]] || return 0
    while IFS= read -r pkg; do
        if [[ -n "$pkg" ]]; then
            AUR_PKGS+=("$pkg")
        fi
    done < <(ib_read_pkg_list "$f")
}

# Always include base profile
add_profile_file "$REPO_ROOT/profiles/00-base.list"

IFS=',' read -ra PROF_ARR <<< "$PROFILES"
for p in "${PROF_ARR[@]}"; do
    case "$p" in
        base)     ;; # already added
        hyprland) add_profile_file "$REPO_ROOT/profiles/10-hyprland.list" ;;
        apps)
            add_profile_file "$REPO_ROOT/profiles/20-apps.list"
            if [[ "$WITH_AUR" == "1" ]]; then add_aur_profile_file "$REPO_ROOT/profiles/20-apps.aur.list"; fi
            ;;
        dev)
            add_profile_file "$REPO_ROOT/profiles/30-dev.list"
            if [[ "$WITH_AUR" == "1" ]]; then add_aur_profile_file "$REPO_ROOT/profiles/30-dev.aur.list"; fi
            ;;
        gaming)
            add_profile_file "$REPO_ROOT/profiles/40-gaming.list"
            if [[ "$WITH_AUR" == "1" ]]; then add_aur_profile_file "$REPO_ROOT/profiles/40-gaming.aur.list"; fi
            ;;
        *)        ib_die "Unknown profile: '$p'" ;;
    esac
done

if [[ ${#AUR_PKGS[@]} -gt 0 ]]; then
    mapfile -t AUR_PKGS < <(printf "%s\n" "${AUR_PKGS[@]}" | awk '!seen[$0]++')
fi

# Add kernel, headers, microcode, and GPU stack packages from ibasho-hw
if [[ -n "$IBASHO_KERNEL_PKG" ]]; then PKGS+=("$IBASHO_KERNEL_PKG"); fi
if [[ -n "$IBASHO_KERNEL_HEADERS_PKG" ]]; then PKGS+=("$IBASHO_KERNEL_HEADERS_PKG"); fi
if [[ -n "$IBASHO_MICROCODE_PKG" ]]; then PKGS+=("$IBASHO_MICROCODE_PKG"); fi
for gp in $IBASHO_GPU_REPO_PKGS; do
    PKGS+=("$gp")
done

# Deduplicate package list while preserving order
mapfile -t PKGS < <(printf "%s\n" "${PKGS[@]}" | awk '!seen[$0]++')

# Hard safety invariant check: never allow nvidia-open when Maxwell/Pascal guard is active
if [[ "$IBASHO_BLOCK_NVIDIA_OPEN" == "1" ]]; then
    for pkg in "${PKGS[@]}"; do
        if [[ "$pkg" == nvidia-open* || "$pkg" == "nvidia" || "$pkg" == "nvidia-dkms" ]]; then
            ib_die "SAFETY STOP: '$pkg' is blocked for $IBASHO_GPU_ARCH!"
        fi
    done
fi

# Password handling
if [[ -z "$USER_PASS" ]]; then
    if [[ "$ASSUME_YES" == "1" ]]; then
        USER_PASS="ibasho"
        ib_warn "Using default password 'ibasho' (--yes mode). Change it after login with 'passwd'!"
    else
        read -r -s -p "Enter password for user '$USERNAME' (and root): " USER_PASS
        echo ""
        read -r -s -p "Confirm password: " USER_PASS_CONFIRM
        echo ""
        [[ "$USER_PASS" == "$USER_PASS_CONFIRM" && -n "$USER_PASS" ]] || ib_die "Passwords did not match or were empty."
    fi
fi

# Show final installation summary
ib_banner "Installation Plan"
if [[ -n "$AUTO_DISK" ]]; then
    printf "  Disk Mode   : AUTO-WIPE %s (GPT: 512M EFI + ext4 root)\n" "$AUTO_DISK"
else
    printf "  Disk Mode   : DUAL-BOOT SAFE (root=%s [ext4], efi=%s [preserved])\n" "$EXISTING_ROOT" "$EXISTING_EFI"
fi
printf "  User / Host : %s@%s (shell: fish, terminal: foot)\n" "$USERNAME" "$HOSTNAME"
printf "  Login / KB  : %s | EN/RU toggle: %s\n" \
    "$([[ "$AUTOLOGIN" == "1" ]] && echo "autologin -> Hyprland" || echo "tuigreet login screen")" \
    "$KB_TOGGLE"
printf "  Timezone    : %s\n" "$TIMEZONE"
printf "  Profiles    : %s (%d official packages)\n" "$PROFILES" "${#PKGS[@]}"
if [[ "$WITH_AUR" == "1" && ${#AUR_PKGS[@]} -gt 0 ]]; then
    printf "  AUR pkgs    : %s (%d packages via yay)\n" "${AUR_PKGS[*]}" "${#AUR_PKGS[@]}"
elif [[ "$WITH_AUR" == "0" ]]; then
    printf "  AUR pkgs    : skipped (--no-aur)\n"
fi
if [[ ${#EXTRA_MOUNTS[@]} -gt 0 ]]; then
    printf "  Extra HDDs  : %s (nofail)\n" "${EXTRA_MOUNTS[*]}"
fi
printf "  GPU Stack   : %s (Hyprland profile: %s)\n" "$IBASHO_GPU_STACK" "$IBASHO_HYPR_PROFILE"
if [[ -n "$IBASHO_GPU_AUR_PKGS" ]]; then
    printf "  GPU AUR pkgs: %s (will be built post-base)\n" "$IBASHO_GPU_AUR_PKGS"
fi
echo ""

if [[ "$ASSUME_YES" != "1" ]]; then
    read -r -p "Proceed with installation? [y/N]: " ans
    [[ "$ans" =~ ^[Yy]$ ]] || ib_die "Installation cancelled by user."
fi

# 5. Prepare disk/partitions (exact space & Windows/EFI safety guards run BEFORE any disk write)
IB_INSTALL_DIRTY=1
if [[ -n "$AUTO_DISK" ]]; then
    ib_prepare_auto_wipe_disk "$AUTO_DISK" "$FORCE_WIPE" "$PROFILES"
else
    ib_prepare_dualboot_partitions "$EXISTING_ROOT" "$EXISTING_EFI" "$PROFILES"
fi

# 6. Enable multilib + parallel downloads in Live ISO pacman.conf before pacstrap
ib_info "Enabling [multilib] and ParallelDownloads in pacman..."
sed -i 's/^#ParallelDownloads/ParallelDownloads/' /etc/pacman.conf
ib_enable_multilib /etc/pacman.conf
pacman -Sy --noconfirm archlinux-keyring

# 7. Install base & profile packages via pacstrap
ib_info "Running pacstrap (${#PKGS[@]} packages)..."
pacstrap -K /mnt "${PKGS[@]}"
ib_ok "pacstrap completed cleanly."

# 8. Generate fstab (+ optional extra data drives with nofail)
ib_info "Generating /etc/fstab..."
genfstab -U /mnt >> /mnt/etc/fstab
if [[ ${#EXTRA_MOUNTS[@]} -gt 0 ]]; then
    for em in "${EXTRA_MOUNTS[@]}"; do
        ib_append_extra_fstab_entry /mnt "${em%%:*}" "${em#*:}"
    done
fi

# 9. Stage ibasho-os assets, compiled C utilities, and hardware plan into target system
ib_info "Installing ibasho-hw, ibasho-ctl, and staging IbashoOS configuration into /mnt..."
install -Dm755 "$HW_BIN" /mnt/usr/local/bin/ibasho-hw
install -Dm755 "$CTL_BIN" /mnt/usr/local/bin/ibasho-ctl
install -Dm644 "$HW_ENV_TMP" /mnt/etc/ibasho/hardware.env

mkdir -p /mnt/opt/ibasho-os
cp -a "$REPO_ROOT/tools" "$REPO_ROOT/profiles" "$REPO_ROOT/configs" "$REPO_ROOT/installer" /mnt/opt/ibasho-os/
chmod +x /mnt/opt/ibasho-os/installer/*.sh /mnt/opt/ibasho-os/installer/lib/*.sh

# Carry SSH authorized_keys into VM installations for effortless dev/testing
if [[ "$IBASHO_VM_TYPE" != "bare-metal" && -f /root/.ssh/authorized_keys ]]; then
    install -Dm600 /root/.ssh/authorized_keys /mnt/root/.ibasho-vm-pubkey
fi

# Save install metadata for chroot script (outside /tmp because arch-chroot mounts tmpfs on /tmp)
cat > /mnt/etc/ibasho/install.vars <<EOF
IBASHO_USER="$USERNAME"
IBASHO_PASS="$USER_PASS"
IBASHO_HOSTNAME="$HOSTNAME"
IBASHO_TIMEZONE="$TIMEZONE"
IBASHO_PROFILES="$PROFILES"
IBASHO_WITH_AUR="$WITH_AUR"
IBASHO_AUTOLOGIN="$AUTOLOGIN"
IBASHO_KB_TOGGLE="$KB_TOGGLE"
EOF
chmod 600 /mnt/etc/ibasho/install.vars

# 10. Run chroot setup
ib_info "Entering arch-chroot to configure IbashoOS..."
arch-chroot /mnt /opt/ibasho-os/installer/chroot-setup.sh
rm -f /mnt/etc/ibasho/install.vars /mnt/root/.ibasho-vm-pubkey "$HW_ENV_TMP"
ib_info "Flushing disk buffers and cleanly unmounting /mnt..."
sync
ib_unmount_target || true
trap - INT TERM EXIT
IB_INSTALL_DIRTY=0

ib_banner "IbashoOS Installation Complete!"
ib_ok "Installed onto /mnt with ext4 + GRUB + $IBASHO_GPU_STACK."
if [[ "$IBASHO_VM_TYPE" != "bare-metal" ]]; then
    ib_info "VM detected: SSH + VirtualBox guest services enabled. Eject ISO and reboot!"
else
    ib_info "Remove installation media and reboot into IbashoOS (Komorebi)."
fi
