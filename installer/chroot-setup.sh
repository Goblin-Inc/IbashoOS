#!/usr/bin/env bash
# Runs inside arch-chroot to configure IbashoOS base system, GRUB, users, and services.

set -euo pipefail

REPO_ROOT="/opt/ibasho-os"
# shellcheck source=lib/common.sh
source "$REPO_ROOT/installer/lib/common.sh"
# shellcheck source=/dev/null
source /etc/ibasho/hardware.env
# shellcheck source=/dev/null
source /etc/ibasho/install.vars

ib_banner "Chroot System Configuration"

# 1. Timezone & clock
ib_info "Setting timezone to $IBASHO_TIMEZONE..."
ln -sf "/usr/share/zoneinfo/$IBASHO_TIMEZONE" /etc/localtime
hwclock --systohc

# 2. Locales (EN + RU) & console font with Cyrillic support
ib_info "Generating locales (en_US.UTF-8 + ru_RU.UTF-8)..."
sed -i 's/^#en_US.UTF-8 UTF-8/en_US.UTF-8 UTF-8/' /etc/locale.gen
sed -i 's/^#ru_RU.UTF-8 UTF-8/ru_RU.UTF-8 UTF-8/' /etc/locale.gen
locale-gen
cat > /etc/locale.conf <<EOF
LANG=en_US.UTF-8
LC_TIME=ru_RU.UTF-8
EOF
cat > /etc/vconsole.conf <<EOF
KEYMAP=us
FONT=cyr-sun16
EOF

# 3. Hostname & hosts
ib_info "Setting hostname '$IBASHO_HOSTNAME'..."
echo "$IBASHO_HOSTNAME" > /etc/hostname
cat > /etc/hosts <<EOF
127.0.0.1   localhost
::1         localhost
127.0.1.1   ${IBASHO_HOSTNAME}.localdomain ${IBASHO_HOSTNAME}
EOF

# 4. Pacman polish (Color, ILoveCandy, ParallelDownloads, multilib)
ib_info "Configuring /etc/pacman.conf..."
sed -i 's/^#Color/Color/' /etc/pacman.conf
sed -i 's/^#ParallelDownloads/ParallelDownloads/' /etc/pacman.conf
if ! grep -q '^ILoveCandy' /etc/pacman.conf; then
    sed -i '/^Color$/a ILoveCandy' /etc/pacman.conf
fi
ib_enable_multilib /etc/pacman.conf

# 5. Branding (IbashoOS Komorebi, keeping ID_LIKE=arch)
install -Dm644 "$REPO_ROOT/configs/system/ibasho-release" /etc/ibasho-release
install -Dm644 "$REPO_ROOT/configs/system/os-release" /etc/os-release

# 6. Users, Fish default shell, sudo
ib_info "Creating user '$IBASHO_USER' (default shell: fish)..."
if ! id "$IBASHO_USER" >/dev/null 2>&1; then
    useradd -m -G wheel,audio,video,storage -s /usr/bin/fish "$IBASHO_USER"
fi
if getent group gamemode >/dev/null 2>&1; then
    usermod -aG gamemode "$IBASHO_USER"
fi
if getent group vboxsf >/dev/null 2>&1; then
    usermod -aG vboxsf "$IBASHO_USER"
fi

echo "root:${IBASHO_PASS}" | chpasswd
echo "${IBASHO_USER}:${IBASHO_PASS}" | chpasswd

cat > /etc/sudoers.d/10-ibasho-wheel <<EOF
%wheel ALL=(ALL:ALL) ALL
EOF
chmod 440 /etc/sudoers.d/10-ibasho-wheel

# Carry SSH key for VM dev workflow
if [[ "$IBASHO_VM_TYPE" != "bare-metal" && -f /root/.ibasho-vm-pubkey ]]; then
    install -Dm700 -d /root/.ssh
    install -Dm600 /root/.ibasho-vm-pubkey /root/.ssh/authorized_keys
    install -Dm700 -o "$IBASHO_USER" -g "$IBASHO_USER" -d "/home/$IBASHO_USER/.ssh"
    install -Dm600 -o "$IBASHO_USER" -g "$IBASHO_USER" /root/.ibasho-vm-pubkey "/home/$IBASHO_USER/.ssh/authorized_keys"
    # Allow root key-only login in VM for automated testing
    cat > /etc/ssh/sshd_config.d/90-ibasho-vm.conf <<EOF
PermitRootLogin prohibit-password
PasswordAuthentication yes
EOF
fi

# 7. Sysctl, ZRAM & Timeshift
ib_info "Applying sysctl, ZRAM, and Timeshift configs..."
install -Dm644 "$REPO_ROOT/configs/system/99-ibasho-sysctl.conf" /etc/sysctl.d/99-ibasho-sysctl.conf

if [[ "$IBASHO_ZRAM_ENABLE" == "1" ]]; then
    sed "s/@ZRAM_MB@/${IBASHO_ZRAM_MB}/g" \
        "$REPO_ROOT/configs/system/zram-generator.conf.tmpl" \
        > /etc/systemd/zram-generator.conf
fi

ROOT_UUID="$(findmnt -no UUID / || true)"
if [[ -n "$ROOT_UUID" ]]; then
    mkdir -p /etc/timeshift
    sed "s/@ROOT_UUID@/${ROOT_UUID}/g" \
        "$REPO_ROOT/configs/system/timeshift.json.tmpl" \
        > /etc/timeshift/timeshift.json
fi

# 8. Install GPU AUR drivers (e.g. nvidia-580xx-dkms on GTX 960 Maxwell) BEFORE mkinitcpio
NVIDIA_MODULES_READY=1
if [[ -n "${IBASHO_GPU_AUR_PKGS:-}" ]]; then
    ib_info "Syncing pacman databases (including [multilib]) before GPU AUR build..."
    pacman -Sy --noconfirm || true
    ib_info "Building GPU AUR packages (${IBASHO_GPU_AUR_PKGS}) before initramfs generation..."
    # shellcheck disable=SC2086
    if bash "$REPO_ROOT/installer/install-aur.sh" "$IBASHO_USER" $IBASHO_GPU_AUR_PKGS; then
        ib_ok "GPU AUR packages built cleanly."
    else
        ib_warn "GPU AUR build failed; skipping nvidia initramfs modules so system stays safely bootable."
        NVIDIA_MODULES_READY=0
    fi
fi

# 9. Configure mkinitcpio according to ibasho-hw
ib_info "Configuring mkinitcpio..."
if [[ -n "$IBASHO_INITRAMFS_MODULES" && "$NVIDIA_MODULES_READY" == "1" ]]; then
    sed -i "s/^MODULES=(.*)/MODULES=(${IBASHO_INITRAMFS_MODULES})/" /etc/mkinitcpio.conf
fi
if [[ "$IBASHO_STRIP_KMS_HOOK" == "1" && "$NVIDIA_MODULES_READY" == "1" ]]; then
    sed -i -E 's/(^HOOKS=\([^)]*)\bkms\b ?/\1/' /etc/mkinitcpio.conf
fi
mkinitcpio -P

# 9. Configure & install GRUB (UEFI + os-prober for Windows dual-boot)
ib_info "Installing GRUB UEFI bootloader (with os-prober enabled)..."
sed -i 's/^GRUB_DISTRIBUTOR=.*/GRUB_DISTRIBUTOR="IbashoOS"/' /etc/default/grub
sed -i 's/^#GRUB_DISABLE_OS_PROBER=false/GRUB_DISABLE_OS_PROBER=false/' /etc/default/grub
if ! grep -q '^GRUB_DISABLE_OS_PROBER=false' /etc/default/grub; then
    echo 'GRUB_DISABLE_OS_PROBER=false' >> /etc/default/grub
fi
if [[ -n "$IBASHO_KERNEL_PARAMS" ]]; then
    sed -i "s|^GRUB_CMDLINE_LINUX_DEFAULT=\"\\([^\"]*\\)\"|GRUB_CMDLINE_LINUX_DEFAULT=\"\\1 ${IBASHO_KERNEL_PARAMS}\"|" /etc/default/grub
fi

grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=IbashoOS
if [[ "$IBASHO_VM_TYPE" != "bare-metal" ]]; then
    # Also populate fallback EFI/BOOT/BOOTX64.EFI in VMs whose NVRAM may reset
    grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=IbashoOS --removable
fi
grub-mkconfig -o /boot/grub/grub.cfg

# 10. Firewall (UFW) safe baseline
ib_info "Configuring UFW firewall..."
sed -i 's/^ENABLED=no/ENABLED=yes/' /etc/ufw/ufw.conf || true
ufw default deny incoming || true
ufw default allow outgoing || true
if [[ "$IBASHO_VM_TYPE" != "bare-metal" ]]; then
    ufw allow 22/tcp || true
fi

# 11. Enable core systemd services
ib_info "Enabling systemd services..."
systemctl enable NetworkManager.service
systemctl enable systemd-timesyncd.service
systemctl enable cronie.service
systemctl enable ufw.service

if [[ "$IBASHO_VM_TYPE" == "virtualbox" ]]; then
    systemctl enable vboxservice.service || true
elif [[ "$IBASHO_VM_TYPE" == "vmware" ]]; then
    systemctl enable vmtoolsd.service || true
elif [[ "$IBASHO_VM_TYPE" == "qemu-kvm" ]]; then
    systemctl enable qemu-guest-agent.service || true
fi

if [[ "$IBASHO_VM_TYPE" != "bare-metal" ]]; then
    systemctl enable sshd.service
fi

if systemctl list-unit-files bluetooth.service >/dev/null 2>&1; then
    systemctl enable bluetooth.service || true
fi

# Ensure XDG user directories exist on first login
sudo -H -u "$IBASHO_USER" xdg-user-dirs-update || true

# Install profile AUR packages (yay-bin + VS Code, Antigravity, Vesktop, ProtonUp-Qt, etc.)
if [[ "${IBASHO_WITH_AUR:-0}" == "1" ]]; then
    declare -a PROFILE_AUR_PKGS=()
    add_aur_list() {
        local f="$1"
        [[ -f "$f" ]] || return 0
        while IFS= read -r pkg; do
            [[ -n "$pkg" ]] && PROFILE_AUR_PKGS+=("$pkg")
        done < <(ib_read_pkg_list "$f")
    }

    IFS=',' read -ra CHROOT_PROFS <<< "${IBASHO_PROFILES:-base}"
    for p in "${CHROOT_PROFS[@]}"; do
        case "$p" in
            all)
                add_aur_list "$REPO_ROOT/profiles/20-apps.aur.list"
                add_aur_list "$REPO_ROOT/profiles/30-dev.aur.list"
                add_aur_list "$REPO_ROOT/profiles/40-gaming.aur.list"
                ;;
            apps)   add_aur_list "$REPO_ROOT/profiles/20-apps.aur.list" ;;
            dev)    add_aur_list "$REPO_ROOT/profiles/30-dev.aur.list" ;;
            gaming) add_aur_list "$REPO_ROOT/profiles/40-gaming.aur.list" ;;
        esac
    done

    if [[ ${#PROFILE_AUR_PKGS[@]} -gt 0 ]]; then
        mapfile -t PROFILE_AUR_PKGS < <(printf "%s\n" "${PROFILE_AUR_PKGS[@]}" | awk '!seen[$0]++')
        ib_info "Installing ${#PROFILE_AUR_PKGS[@]} profile AUR packages via yay (${PROFILE_AUR_PKGS[*]})..."
        pacman -Sy --noconfirm || true
        if ! bash "$REPO_ROOT/installer/install-aur.sh" "$IBASHO_USER" "${PROFILE_AUR_PKGS[@]}"; then
            ib_warn "One or more AUR packages failed to build; base IbashoOS remains intact and bootable."
        fi
    fi
fi

# Deploy Komorebi desktop configs automatically if Hyprland was included in profiles
if command -v Hyprland >/dev/null 2>&1 || command -v start-hyprland >/dev/null 2>&1; then
    bash "$REPO_ROOT/installer/setup-desktop.sh" --user "$IBASHO_USER" --configs-only

    # Apply chosen keyboard layout toggle (if changed from default grp:alt_shift_toggle)
    if [[ -n "${IBASHO_KB_TOGGLE:-}" && "$IBASHO_KB_TOGGLE" != "grp:alt_shift_toggle" ]]; then
        ib_info "Applying EN/RU keyboard layout toggle: $IBASHO_KB_TOGGLE..."
        for lua_cfg in "/home/$IBASHO_USER/.config/hypr/hyprland.lua" "/etc/skel/.config/hypr/hyprland.lua"; do
            if [[ -f "$lua_cfg" ]]; then
                sed -i "s|kb_options         = \"grp:alt_shift_toggle\"|kb_options         = \"${IBASHO_KB_TOGGLE}\"|" "$lua_cfg"
                if [[ "$IBASHO_KB_TOGGLE" == "grp:win_space_toggle" ]]; then
                    sed -i '/+ Space.*menu/s/^/-- /' "$lua_cfg"
                fi
            fi
        done
        chown "$IBASHO_USER:$IBASHO_USER" "/home/$IBASHO_USER/.config/hypr/hyprland.lua" 2>/dev/null || true
    fi

    # Apply chosen login mode (autologin vs tuigreet)
    if [[ "${IBASHO_AUTOLOGIN:-0}" == "1" && -f /etc/greetd/config.toml ]]; then
        ib_info "Configuring greetd auto-login for user '$IBASHO_USER'..."
        cat > /etc/greetd/config.toml <<EOF
[terminal]
vt = 1

[initial_session]
command = "/usr/local/bin/ibasho-session"
user = "${IBASHO_USER}"

[default_session]
command = "tuigreet --time --remember --remember-user-session --asterisks --greeting '居場所  IbashoOS (Komorebi)' --cmd /usr/local/bin/ibasho-session"
user = "greeter"
EOF
    fi
fi

ib_ok "Chroot configuration finished cleanly!"
