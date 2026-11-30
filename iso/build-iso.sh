#!/usr/bin/env bash
# IbashoOS (Komorebi) Graphical LiveCD ISO Builder using official archiso (releng base)
# Boots directly into live Hyprland + QuickShell + Engawa wallpaper + auto-opened installer!
# Must be run as root on an Arch Linux / IbashoOS host with `archiso` installed.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=../installer/lib/common.sh
source "$REPO_ROOT/installer/lib/common.sh"

WORK_DIR="/var/tmp/ibasho-archiso-work"
PROFILE_DIR="/var/tmp/ibasho-archiso-profile"
OUT_DIR="${1:-$REPO_ROOT/out}"

[[ $EUID -eq 0 ]] || ib_die "Run build-iso.sh as root."
command -v mkarchiso >/dev/null 2>&1 || ib_die "'archiso' is not installed (run: pacman -S archiso)."
[[ -d /usr/share/archiso/configs/releng ]] || ib_die "Upstream releng archiso profile not found."

ib_banner "Building IbashoOS (Komorebi v0.2.0) Graphical LiveCD ISO"

# 1. Compile fresh C11 binaries (ibasho-hw & ibasho-ctl)
ib_info "Compiling ibasho-hw and ibasho-ctl..."
make -C "$REPO_ROOT/tools/ibasho-hw" clean all
make -C "$REPO_ROOT/tools/ibasho-ctl" clean all

# 2. Prepare clean archiso profile based on official releng
ib_info "Preparing archiso profile in $PROFILE_DIR..."
rm -rf "$PROFILE_DIR" "$WORK_DIR"
mkdir -p "$OUT_DIR"
cp -a /usr/share/archiso/configs/releng "$PROFILE_DIR"

# 3. Customize profiledef.sh (branding, fast zstd squashfs compression, permissions)
ib_info "Applying IbashoOS branding & fast zstd squashfs to profiledef.sh..."
sed -i 's/^iso_name=.*/iso_name="ibasho-os"/' "$PROFILE_DIR/profiledef.sh"
sed -i 's/^iso_label=.*/iso_label="IBASHO_020"/' "$PROFILE_DIR/profiledef.sh"
sed -i 's/^iso_publisher=.*/iso_publisher="IbashoOS <https:\/\/github.com\/ibasho-os>"/' "$PROFILE_DIR/profiledef.sh"
sed -i 's/^iso_application=.*/iso_application="IbashoOS (Komorebi) Graphical LiveCD"/' "$PROFILE_DIR/profiledef.sh"
sed -i 's/^iso_version=.*/iso_version="0.2.0-komorebi"/' "$PROFILE_DIR/profiledef.sh"
sed -i "s|^airootfs_image_tool_options=.*|airootfs_image_tool_options=('-comp' 'zstd' '-Xcompression-level' '6' '-b' '1M')|" "$PROFILE_DIR/profiledef.sh"

sed -i '/^file_permissions=(/a\
  ["/etc/shadow"]="0:0:400"\
  ["/etc/sudoers.d/10-ibasho-live"]="0:0:440"\
  ["/usr/local/bin/ibasho-hw"]="0:0:755"\
  ["/usr/local/bin/ibasho-ctl"]="0:0:755"\
  ["/usr/local/bin/ibasho-install"]="0:0:755"\
  ["/usr/local/bin/ibasho-live-session"]="0:0:755"\
  ["/usr/local/bin/ibasho-live-welcome"]="0:0:755"\
  ["/usr/local/bin/ibasho-session"]="0:0:755"\
  ["/usr/local/bin/ibasho-wallpaper"]="0:0:755"\
  ["/usr/local/bin/ibasho-powermenu"]="0:0:755"\
  ["/usr/local/bin/ibasho-apps"]="0:0:755"\
  ["/usr/local/bin/ibasho-menu"]="0:0:755"\
  ["/usr/local/bin/ibasho-sysinfo"]="0:0:755"\
  ["/usr/local/bin/ibasho-osd"]="0:0:755"\
  ["/usr/local/bin/ibasho-shell-run"]="0:0:755"\
  ["/opt/ibasho-os/installer/ibasho-install.sh"]="0:0:755"\
  ["/opt/ibasho-os/installer/ibasho-install-wizard.sh"]="0:0:755"\
  ["/opt/ibasho-os/installer/chroot-setup.sh"]="0:0:755"\
  ["/opt/ibasho-os/installer/setup-desktop.sh"]="0:0:755"\
  ["/opt/ibasho-os/installer/install-aur.sh"]="0:0:755"\
  ["/opt/ibasho-os/tools/ibasho-hw/ibasho-hw"]="0:0:755"\
  ["/opt/ibasho-os/tools/ibasho-ctl/ibasho-ctl"]="0:0:755"' "$PROFILE_DIR/profiledef.sh"

# 4. Customize boot menu labels & expand Live RAM cow_spacesize=2G for comfortable browsing
ib_info "Customizing boot menus & setting cow_spacesize=2G..."
find "$PROFILE_DIR/efiboot" "$PROFILE_DIR/grub" "$PROFILE_DIR/syslinux" -type f 2>/dev/null | while IFS= read -r f; do
    sed -i 's/Arch Linux install medium/IbashoOS (Komorebi) LiveCD/g' "$f" || true
    sed -i 's/Arch Linux/IbashoOS (Komorebi)/g' "$f" || true
    sed -i 's/archisosearchuuid=%ARCHISO_UUID%/archisosearchuuid=%ARCHISO_UUID% cow_spacesize=2G/g' "$f" || true
done

# 5. Add complete Graphical LiveCD packages (Hyprland + QuickShell + Firefox + Dolphin + Audio + Net)
ib_info "Adding Graphical LiveCD packages to packages.x86_64..."
sed -i '/^virtualbox-guest-utils-nox$/d' "$PROFILE_DIR/packages.x86_64"
cat >> "$PROFILE_DIR/packages.x86_64" <<'EOF'

# === IbashoOS Graphical LiveCD Desktop & Hardware Support ===
mesa
vulkan-swrast
vulkan-nouveau
vulkan-radeon
vulkan-intel
virtualbox-guest-utils
pipewire-jack
qt6-multimedia-ffmpeg

# Wayland compositor, QuickShell flow bar & plumbing
hyprland
quickshell
swaybg
fuzzel
mako
hyprlock
hypridle
greetd
greetd-tuigreet
polkit-kde-agent
xdg-desktop-portal-hyprland
xdg-desktop-portal-gtk
qt5-wayland
qt6-wayland
wl-clipboard
cliphist
grim
slurp
playerctl
brightnessctl

# Audio & Networking GUI
pipewire
pipewire-alsa
pipewire-pulse
wireplumber
pavucontrol
networkmanager
network-manager-applet
nm-connection-editor
bluez
bluez-utils
blueman
upower
power-profiles-daemon
rtkit
alsa-utils
alsa-firmware
mesa-utils
gptfdisk

# Usable Live Apps & Wabi-Sabi Themes/Fonts
foot
fish
fastfetch
firefox
dolphin
ark
kio-extras
archlinux-xdg-menu
imv
qt6ct
kvantum
breeze
breeze-icons
adw-gtk-theme
papirus-icon-theme
noto-fonts
noto-fonts-cjk
noto-fonts-emoji
ttf-jetbrains-mono-nerd
ttf-dejavu

# Installer & CLI tools
sudo
libnotify
git
ntfs-3g
os-prober
jq
python
vim
nano
EOF
awk '!seen[$0]++' "$PROFILE_DIR/packages.x86_64" > "$PROFILE_DIR/packages.x86_64.tmp"
mv "$PROFILE_DIR/packages.x86_64.tmp" "$PROFILE_DIR/packages.x86_64"

# 6. Populate airootfs with binaries, Live session scripts, Komorebi configs & wallpapers
AIROOT="$PROFILE_DIR/airootfs"

# Compiled C11 tools & session/installer scripts
install -Dm755 "$REPO_ROOT/tools/ibasho-hw/ibasho-hw"                   "$AIROOT/usr/local/bin/ibasho-hw"
install -Dm755 "$REPO_ROOT/tools/ibasho-ctl/ibasho-ctl"                 "$AIROOT/usr/local/bin/ibasho-ctl"
install -Dm755 "$REPO_ROOT/installer/ibasho-install-wizard.sh"          "$AIROOT/usr/local/bin/ibasho-install"
install -Dm755 "$REPO_ROOT/iso/live-files/ibasho-live-session"          "$AIROOT/usr/local/bin/ibasho-live-session"
install -Dm755 "$REPO_ROOT/iso/live-files/ibasho-live-welcome"          "$AIROOT/usr/local/bin/ibasho-live-welcome"
install -Dm755 "$REPO_ROOT/configs/hypr/ibasho-session"                 "$AIROOT/usr/local/bin/ibasho-session"
install -Dm755 "$REPO_ROOT/configs/hypr/ibasho-wallpaper"               "$AIROOT/usr/local/bin/ibasho-wallpaper"
install -Dm755 "$REPO_ROOT/configs/hypr/ibasho-powermenu"               "$AIROOT/usr/local/bin/ibasho-powermenu"
install -Dm755 "$REPO_ROOT/configs/quickshell/ibasho-apps"              "$AIROOT/usr/local/bin/ibasho-apps"
install -Dm755 "$REPO_ROOT/configs/quickshell/ibasho-menu"              "$AIROOT/usr/local/bin/ibasho-menu"
install -Dm755 "$REPO_ROOT/configs/quickshell/ibasho-sysinfo"           "$AIROOT/usr/local/bin/ibasho-sysinfo"
install -Dm755 "$REPO_ROOT/configs/quickshell/ibasho-osd"               "$AIROOT/usr/local/bin/ibasho-osd"
install -Dm755 "$REPO_ROOT/configs/quickshell/ibasho-shell-run"         "$AIROOT/usr/local/bin/ibasho-shell-run"

# Desktop launcher entry ("Install IbashoOS" in Win+D menu)
install -Dm644 "$REPO_ROOT/iso/live-files/ibasho-install.desktop"       "$AIROOT/usr/share/applications/ibasho-install.desktop"

# Branding, banners & greetd auto-login config
install -Dm644 "$REPO_ROOT/configs/system/ibasho-release"               "$AIROOT/etc/ibasho-release"
install -Dm644 "$REPO_ROOT/configs/system/os-release"                   "$AIROOT/etc/os-release"
install -Dm644 "$REPO_ROOT/iso/motd"                                    "$AIROOT/etc/motd"
install -Dm644 "$REPO_ROOT/configs/fastfetch/ibasho-logo.txt"           "$AIROOT/etc/ibasho-live-banner"
install -Dm644 "$REPO_ROOT/iso/live-files/greetd-live.toml"             "$AIROOT/etc/greetd/config.toml"
install -Dm644 "$REPO_ROOT/configs/qt-gtk/komorebi.conf"                "$AIROOT/usr/share/qt6ct/colors/komorebi.conf"
touch "$AIROOT/etc/ibasho-live"

# FullHD Wallpapers (convert WebP 03-village.jpg if needed)
mkdir -p "$AIROOT/usr/share/backgrounds/ibasho"
for wall in "$REPO_ROOT"/configs/hypr/wallpapers/*; do
    [[ -f "$wall" ]] && install -Dm644 "$wall" "$AIROOT/usr/share/backgrounds/ibasho/$(basename "$wall")"
done
if [[ -f "$AIROOT/usr/share/backgrounds/ibasho/03-village.jpg" ]] && command -v ffmpeg >/dev/null 2>&1; then
    if file "$AIROOT/usr/share/backgrounds/ibasho/03-village.jpg" | grep -qi webp; then
        ib_info "Converting 03-village.jpg to native JPEG for LiveCD..."
        ffmpeg -y -loglevel error -i "$AIROOT/usr/share/backgrounds/ibasho/03-village.jpg" -q:v 2 /tmp/ibasho-v.jpg
        mv /tmp/ibasho-v.jpg "$AIROOT/usr/share/backgrounds/ibasho/03-village.jpg"
    fi
fi

# Bake complete /opt/ibasho-os repo (with native JPEG wallpaper)
mkdir -p "$AIROOT/opt/ibasho-os"
cp -a "$REPO_ROOT/tools" "$REPO_ROOT/profiles" "$REPO_ROOT/configs" "$REPO_ROOT/installer" "$AIROOT/opt/ibasho-os/"
cp -f "$AIROOT/usr/share/backgrounds/ibasho/03-village.jpg" "$AIROOT/opt/ibasho-os/configs/hypr/wallpapers/03-village.jpg"

# Deploy complete Komorebi desktop configs into /home/ibasho (live user)
LIVE_HOME="$AIROOT/home/ibasho"
mkdir -p \
    "$LIVE_HOME/.config/hypr" \
    "$LIVE_HOME/.config/quickshell" \
    "$LIVE_HOME/.config/systemd/user" \
    "$LIVE_HOME/.config/fuzzel" \
    "$LIVE_HOME/.config/mako" \
    "$LIVE_HOME/.config/foot" \
    "$LIVE_HOME/.config/fish" \
    "$LIVE_HOME/.config/fastfetch" \
    "$LIVE_HOME/.config/gtk-3.0" \
    "$LIVE_HOME/.config/gtk-4.0" \
    "$LIVE_HOME/.config/qt6ct" \
    "$LIVE_HOME/Pictures/Screenshots"

install -m644 "$REPO_ROOT/configs/hypr/hyprland.lua"          "$LIVE_HOME/.config/hypr/hyprland.lua"
install -m644 "$REPO_ROOT/configs/hypr/hyprlock.conf"         "$LIVE_HOME/.config/hypr/hyprlock.conf"
install -m644 "$REPO_ROOT/configs/hypr/hypridle.conf"         "$LIVE_HOME/.config/hypr/hypridle.conf"
install -m644 "$REPO_ROOT/configs/quickshell/shell.qml"       "$LIVE_HOME/.config/quickshell/shell.qml"
install -m644 "$REPO_ROOT/configs/systemd-user/ibasho-shell.service" "$LIVE_HOME/.config/systemd/user/ibasho-shell.service"
install -m644 "$REPO_ROOT/configs/fuzzel/fuzzel.ini"          "$LIVE_HOME/.config/fuzzel/fuzzel.ini"
install -m644 "$REPO_ROOT/configs/mako/config"                "$LIVE_HOME/.config/mako/config"
install -m644 "$REPO_ROOT/configs/foot/foot.ini"              "$LIVE_HOME/.config/foot/foot.ini"
install -m644 "$REPO_ROOT/configs/fish/config.fish"           "$LIVE_HOME/.config/fish/config.fish"
install -m644 "$REPO_ROOT/configs/fastfetch/config.jsonc"     "$LIVE_HOME/.config/fastfetch/config.jsonc"
install -m644 "$REPO_ROOT/configs/fastfetch/ibasho-logo.txt"  "$LIVE_HOME/.config/fastfetch/ibasho-logo.txt"
install -m644 "$REPO_ROOT/configs/qt-gtk/gtk-settings.ini"    "$LIVE_HOME/.config/gtk-3.0/settings.ini"
install -m644 "$REPO_ROOT/configs/qt-gtk/gtk-settings.ini"    "$LIVE_HOME/.config/gtk-4.0/settings.ini"
install -m644 "$REPO_ROOT/configs/qt-gtk/qt6ct.conf"          "$LIVE_HOME/.config/qt6ct/qt6ct.conf"
install -m644 "$REPO_ROOT/configs/dolphin/kdeglobals"         "$LIVE_HOME/.config/kdeglobals"
install -m644 "$REPO_ROOT/configs/dolphin/dolphinrc"          "$LIVE_HOME/.config/dolphinrc"

# 7. Configure Live user 'ibasho' (UID 1000, fish shell, password 'ibasho', passwordless sudo)
ib_info "Configuring live user 'ibasho' & graphical autologin (greetd)..."
LIVE_PASS_HASH="$(openssl passwd -6 ibasho)"

if ! grep -q '^ibasho:' "$AIROOT/etc/passwd" 2>/dev/null; then
    echo "ibasho:x:1000:1000:IbashoOS Live User:/home/ibasho:/usr/bin/fish" >> "$AIROOT/etc/passwd"
fi
if ! grep -q '^ibasho:' "$AIROOT/etc/shadow" 2>/dev/null; then
    echo "ibasho:${LIVE_PASS_HASH}:19800:0:99999:7:::" >> "$AIROOT/etc/shadow"
fi
if [[ -f "$AIROOT/etc/group" ]]; then
    if ! grep -q '^ibasho:' "$AIROOT/etc/group"; then
        echo "ibasho:x:1000:" >> "$AIROOT/etc/group"
    fi
    for grp in wheel audio video storage input; do
        if grep -q "^${grp}:" "$AIROOT/etc/group"; then
            sed -i -E "s/^(${grp}:[^:]*:[^:]*:)(.*)/\1\2,ibasho/; s/:,/: /; s/: /:/" "$AIROOT/etc/group"
        fi
    done
fi
if [[ -f "$AIROOT/etc/gshadow" ]]; then
    if ! grep -q '^ibasho:' "$AIROOT/etc/gshadow"; then
        echo "ibasho:!*::" >> "$AIROOT/etc/gshadow"
    fi
fi

# Also guarantee group memberships & /home/ibasho ownership via systemd sysusers + tmpfiles
mkdir -p "$AIROOT/usr/lib/sysusers.d" "$AIROOT/usr/lib/tmpfiles.d"
cat > "$AIROOT/usr/lib/sysusers.d/90-ibasho-live.conf" <<'EOF'
g ibasho 1000
u ibasho 1000:1000 "IbashoOS Live User" /home/ibasho /usr/bin/fish
m ibasho wheel
m ibasho audio
m ibasho video
m ibasho storage
m ibasho input
EOF
cat > "$AIROOT/usr/lib/tmpfiles.d/90-ibasho-live.conf" <<'EOF'
Z /home/ibasho - ibasho ibasho -
EOF

# Passwordless sudo for live user ONLY inside LiveCD
mkdir -p "$AIROOT/etc/sudoers.d"
echo "ibasho ALL=(ALL:ALL) NOPASSWD: ALL" > "$AIROOT/etc/sudoers.d/10-ibasho-live"

# Locales & Cyrillic console font inside LiveCD
cat > "$AIROOT/etc/locale.conf" <<'EOF'
LANG=en_US.UTF-8
EOF
sed -i 's/^#en_US.UTF-8 UTF-8/en_US.UTF-8 UTF-8/' "$AIROOT/etc/locale.gen" 2>/dev/null || true
sed -i 's/^#ru_RU.UTF-8 UTF-8/ru_RU.UTF-8 UTF-8/' "$AIROOT/etc/locale.gen" 2>/dev/null || true

# 8. Switch LiveCD from tty1 root autologin -> graphical greetd + NetworkManager
rm -rf "$AIROOT/etc/systemd/system/getty@tty1.service.d"
rm -f "$AIROOT/etc/systemd/system/multi-user.target.wants/systemd-networkd.service"
rm -f "$AIROOT/etc/systemd/system/sockets.target.wants/systemd-networkd.socket"
rm -f "$AIROOT/etc/systemd/system/network-online.target.wants/systemd-networkd-wait-online.service"

mkdir -p "$AIROOT/etc/systemd/system/multi-user.target.wants"
ln -sf /usr/lib/systemd/system/greetd.service "$AIROOT/etc/systemd/system/display-manager.service"
ln -sf /usr/lib/systemd/system/NetworkManager.service "$AIROOT/etc/systemd/system/multi-user.target.wants/NetworkManager.service"
ln -sf /usr/lib/systemd/system/bluetooth.service "$AIROOT/etc/systemd/system/multi-user.target.wants/bluetooth.service"
ln -sf /usr/lib/systemd/system/vboxservice.service "$AIROOT/etc/systemd/system/multi-user.target.wants/vboxservice.service"
ln -sf /usr/lib/systemd/system/graphical.target "$AIROOT/etc/systemd/system/default.target"

# 9. Run mkarchiso!
ib_info "Running mkarchiso (zstd fast compression)..."
mkarchiso -v -w "$WORK_DIR" -o "$OUT_DIR" "$PROFILE_DIR"

# 10. Generate SHA256 checksum & clean temporary build files
ISO_FILE="$(ls -t "$OUT_DIR"/ibasho-os-*.iso | head -n1)"
(cd "$OUT_DIR" && sha256sum "$(basename "$ISO_FILE")" > "$(basename "$ISO_FILE").sha256")
rm -rf "$WORK_DIR" "$PROFILE_DIR"

ib_banner "IbashoOS Graphical LiveCD ISO Build Complete!"
ls -lh "$ISO_FILE" "${ISO_FILE}.sha256"
cat "${ISO_FILE}.sha256"
