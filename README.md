<div align="center">

<img src="docs/assets/banner.svg" alt="居場所 · IbashoOS (Komorebi)" width="100%" />

<br />

**A calm, opinionated Arch-based Linux distribution with C11 hardware intelligence, safe Windows dual-boot, and a unified Wabi-Sabi Hyprland + QuickShell desktop.**

[![Release](https://img.shields.io/badge/release-v0.2.0--komorebi-a7c080?style=flat-square)](https://github.com/Goblin-Inc/IbashoOS/releases)
[![Base](https://img.shields.io/badge/base-Arch%20Linux%20(linux--lts)-dbbc7f?style=flat-square)](profiles/00-base.list)
[![Compositor](https://img.shields.io/badge/compositor-Hyprland%200.57%2B%20Lua-83c092?style=flat-square)](configs/hypr/hyprland.lua)
[![Shell](https://img.shields.io/badge/shell-QuickShell%20%2B%20Foot%20%2B%20Fish-d699b6?style=flat-square)](configs/quickshell/shell.qml)
[![Tools](https://img.shields.io/badge/tools-C11%20(%2DWerror)-e69875?style=flat-square)](tools/)
[![Tests](https://img.shields.io/badge/tests-90%20passing-a7c080?style=flat-square)](#3-run-the-automated-test-suites)
[![License](https://img.shields.io/badge/license-MIT-8f998e?style=flat-square)](LICENSE)

**English** · [Русский](README_RU.md) · [Download LiveCD ISO (Releases)](https://github.com/Goblin-Inc/IbashoOS/releases)

<br />

*居場所 (Ibasho) — "a place where you feel at home."*  
*木漏れ日 (Komorebi) — "sunlight filtering through leaves."*

</div>

---

## Screenshots

<p align="center">
  <img src="docs/screenshots/desktop-status.jpg" alt="IbashoOS Komorebi Desktop & ibasho-ctl" width="92%" />
  <br />
  <sub><b>Komorebi Flow Desktop</b> — Unified translucent QuickShell top ribbon (kanji workspaces, native System Tray, Control Center) &amp; <code>ibasho-ctl</code> over Engawa wallpaper.</sub>
</p>

<details>
<summary><b>More screenshots: Hardware Probe &amp; Interactive Dual-Boot Installer</b></summary>
<br />
<p align="center">
  <img src="docs/screenshots/hardware-probe.jpg" alt="ibasho-hw hardware probe" width="88%" />
  <br />
  <sub><code>ibasho-hw --scan</code> — C11 hardware detector &amp; driver planner (CPU, RAM/ZRAM, form factor, GPU architecture, VRAM profile).</sub>
</p>
<br />
<p align="center">
  <img src="docs/screenshots/installer-wizard.jpg" alt="IbashoOS Interactive Installer" width="88%" />
  <br />
  <sub><code>ibasho-install</code> — Smart numbered disk/partition picker, login experience, keyboard toggle, and timezone selector.</sub>
</p>
</details>

---

## Why IbashoOS?

IbashoOS combines **Arch Linux flexibility** with **out-of-the-box reliability** — no broken drivers, no wiped Windows partitions, and no cobbled-together ricing scripts.

- **Zero-guesswork C11 Hardware Intelligence (`ibasho-hw`):**
  - Detects CPU microcode (`intel-ucode` / `amd-ucode`), RAM/ZRAM sizing, VM environment (VirtualBox / VMware / QEMU / Hyper-V), form factor (`laptop` vs `desktop` with UPS & wireless-peripheral filtering), and exact PCI GPU architecture.
  - **Maxwell / Pascal Guard:** Arch's mainline `nvidia` / `nvidia-open` dropped pre-Turing GPUs. On cards like **NVIDIA GTX 960 (GM206)**, `ibasho-hw` hard-blocks `nvidia-open` and `nvidia-utils` conflicts, offering either **`nvidia-580xx-dkms` + `linux-lts`** (full clocks & gaming FPS) or pure open-source **`mesa` + `vulkan-nouveau`**.
- **Unified Wabi-Sabi "Flow" Desktop (Hyprland 0.57+ Lua + QuickShell):**
  - Single cohesive Everforest / Warm Cedar translucent top bar with kanji workspaces (`一 二 三 四 五`), native **System Tray**, scrollable **App Launcher**, laptop-aware **Control Center** (Wi-Fi, Bluetooth, interactive Volume & Brightness sliders, Eco/Balanced/Performance power profiles, auto-hiding Battery indicator), **Power Drawer**, and floating bottom **OSD capsule**.
  - **Self-healing panel:** QuickShell runs under `systemd --user` (`ibasho-shell.service`, `Restart=always`) so killing or crashing the bar revives it automatically within 1 second.
  - Pre-configured **Foot + Fish**, **Dolphin** (fixed Qt6 dark theme, thumbnails, and `kbuildsycoca6` "Open With" associations), **Mako**, **Hyprlock**, and **Hypridle** (native Hyprland 0.57+ Lua DPMS wake).
- **Dual-Boot & Rollback Safety:**
  - `ext4` + `GRUB` (`os-prober` enabled) + pre-configured **Timeshift** snapshots & **`ibasho-ctl snap restore`** (preserves UEFI/Windows GRUB by default via `--skip-grub`).
  - Installer explicitly tags Windows NTFS / BitLocker / MSR / WinRE partitions as **`[WINDOWS — PROTECTED]`**, verifies exact byte/GiB root size (`>= 20 GiB` desktop / `>= 10 GiB` base), and read-only mounts existing Windows EFI partitions to verify **`>= 15 MiB` free** *before* touching any disk.
  - Optional UUID-based **`nofail,x-systemd.device-timeout=5s`** mounting for extra data/game HDDs (NTFS via `ntfs3` or `ext4`).
- **RAM-Resident Graphical LiveCD (`archiso`):**
  - Boots directly via UEFI into the complete Hyprland + QuickShell + Engawa desktop with Firefox, Dolphin, PipeWire audio, NetworkManager, and the interactive installer ready to go.
  - **Runs entirely in RAM:** once booted, you can **safely unplug the USB drive** and keep using the full customized LiveCD session (uses ~4 GiB RAM while running in live mode).

---

## Core C11 Utilities

Both system tools are written in strict portable **C11** (`-std=c11 -O2 -Wall -Wextra -Wpedantic -Werror`, zero external dependencies) with automated test suites.

### `ibasho-hw` — Hardware Detector & Driver Planner
```bash
ibasho-hw --scan                   # Human-readable hardware & driver plan
ibasho-hw --emit-env               # Shell-sourceable IBASHO_* variables
ibasho-hw --emit-json              # Structured JSON report
ibasho-hw --nvidia-mode legacy     # Maxwell/Pascal: nvidia-580xx-dkms + linux-lts
ibasho-hw --nvidia-mode open       # Pure open-source: mesa + vulkan-nouveau
```

### `ibasho-ctl` — System Control & Safe Rollback CLI
```bash
ibasho-ctl status                  # OS, kernel, RAM/ZRAM, form factor, GPU stack, UFW, services
ibasho-ctl doctor                  # 8-point health & Maxwell/Pascal safety audit
ibasho-ctl update [--dry-run]      # Auto Timeshift snapshot -> pacman -Syu -> yay -Sua
ibasho-ctl snap list               # List Timeshift rollback snapshots
ibasho-ctl snap create "note"      # Create a manual Timeshift snapshot
ibasho-ctl snap restore [name]     # Interactive safe restore (fork/execvp, preserves dual-boot GRUB)
ibasho-ctl profile cozy-full       # Switch Hyprland profile: cozy-full | cozy-lite | vm-safe
ibasho-ctl reload                  # Reload Hyprland config & restart QuickShell service
ibasho-ctl wall                    # Cycle curated FullHD Japanese wallpapers (swaybg)
```

---

## Modular Software Profiles

| Profile | File | Contents |
| :--- | :--- | :--- |
| **Base** | [`00-base.list`](profiles/00-base.list) | `linux-lts`, GRUB + `os-prober`, `ntfs-3g`, NetworkManager, PipeWire + WirePlumber + `rtkit`, UFW, `zram-generator`, Timeshift, Foot + Fish, CJK & Nerd fonts |
| **Desktop** | [`10-hyprland.list`](profiles/10-hyprland.list) | Hyprland, QuickShell, `swaybg`, `mako`, `fuzzel`, `hyprlock`, `hypridle`, `greetd` + `tuigreet`, Dolphin + `kio-extras` + `archlinux-xdg-menu`, `qt6ct`, `upower`, `power-profiles-daemon`, Bluetooth |
| **Apps** | [`20-apps.list`](profiles/20-apps.list) + [AUR](profiles/20-apps.aur.list) | Firefox, Telegram, MPV, Ark, imv, Okular, **Vesktop** (AUR) |
| **Dev** | [`30-dev.list`](profiles/30-dev.list) + [AUR](profiles/30-dev.aur.list) | GCC, Clang, NASM, GDB, CMake, Ninja, Python, Node.js, Vim, Nano, **VS Code** & **Antigravity** (AUR) |
| **Gaming** | [`40-gaming.list`](profiles/40-gaming.list) + [AUR](profiles/40-gaming.aur.list) | Steam (`[multilib]`), `ttf-liberation`, PrismLauncher, Gamemode, MangoHud, Gamescope, Wine Staging, Lutris, **ProtonUp-Qt** (AUR) |

---

## Default Keybindings

| Shortcut | Action |
| :--- | :--- |
| `Super + Return` | Open terminal (`foot` + `fish`) |
| `Super + D` / `Super + Space` | Open QuickShell App Launcher |
| `Super + N` | Open QuickShell Control Center (Wi-Fi, BT, Audio, Brightness, Power) |
| `Super + Escape` | Open Power Drawer (Lock / Logout / Reboot / Shutdown) |
| `Super + W` | Cycle Japanese wallpaper (`swaybg`) |
| `Super + E` / `Super + B` | Open File Manager (`dolphin`) / Browser (`firefox`) |
| `Super + Shift + S` / `Print` | Region / Fullscreen screenshot → clipboard + `~/Pictures/Screenshots` |
| `Super + C` | Clipboard history (`cliphist` + `fuzzel`) |
| `Super + L` | Lock screen (`hyprlock`) |
| `Super + Q` / `V` / `F` | Close / Toggle Floating / Fullscreen window |
| `Super + 1..0` | Switch workspace (`一..五` + 6–10) |
| `Super + Shift + R` | Reload Hyprland & restart QuickShell |
| `Alt + Shift` *(configurable)* | Switch keyboard layout (`EN` / `RU`) |
| `3-finger swipe` *(laptops)* | Intentional horizontal workspace switch |

---

## System Requirements & Tested Hardware

### Requirements
- **Architecture & Firmware:** `x86_64` with **UEFI** boot (Secure Boot disabled)
- **RAM:**
  - **LiveCD mode:** **8 GiB recommended** (the entire LiveCD loads into RAM — occupies **~4 GiB**, allowing you to unplug the USB flash drive after boot)
  - **Installed system:** `4 GiB` minimum (`8 GiB+` recommended for desktop + apps)
- **Disk Space:** `>= 20 GiB` for Desktop/Full install (`>= 10 GiB` for Minimal Base)

### Tested Hardware & Status

| Target | Configuration | Status |
| :--- | :--- | :--- |
| **Desktop PC** | Intel Core i5-6600K · NVIDIA GTX 960 (2 GB, Maxwell) · 16 GiB RAM | LiveCD UEFI verified — smooth Hyprland, `ibasho-hw` Maxwell detection |
| **Laptop** | AMD Athlon Silver 7120U · Radeon 610M · 8 GiB DDR4 | LiveCD UEFI verified — Wi-Fi, PipeWire audio, laptop Control Center, smooth UI |
| **VirtualBox (UEFI)** | Virtual machine | LiveCD + full Clean Disk installation verified end-to-end |
| **Windows Dual-Boot** | Mode 2 (beside Windows NTFS + EFI) | Verified by **16 loopback block-device guard tests** (`[WINDOWS — PROTECTED]`, EFI free-space check); live bare-metal dual-boot test planned next |

---

## Installation & Building the ISO

### 1. Download & Boot the Graphical LiveCD
Download the latest `ibasho-os-0.2.0-komorebi-x86_64.iso` and checksum from [**GitHub Releases**](https://github.com/Goblin-Inc/IbashoOS/releases), verify integrity, and flash it to a USB drive (Ventoy, `dd`, or Rufus in **DD mode**):

```bash
sha256sum -c ibasho-os-0.2.0-komorebi-x86_64.iso.sha256
```

Boot in **UEFI mode**. Once the Komorebi desktop appears, the session lives in RAM (you can even remove the USB stick). Launch **Install IbashoOS** from the app launcher or run:

```bash
sudo ibasho-install
```

The interactive wizard walks you through:
1. Hardware probe & Maxwell/Pascal driver strategy (if detected)
2. Profile selection (`Full`, `Desktop`, or `Minimal Base`) & optional AUR installation (`--with-aur` / `--no-aur`)
3. **Mode 1 (Clean Disk)** or **Mode 2 (Dual-Boot Safe beside Windows)** with `[WINDOWS — PROTECTED]` and exact size/EFI guards
4. Optional extra data HDD auto-mounting (`UUID` + `nofail`)
5. Login mode (`tuigreet` or autologin), EN/RU layout toggle, identity, and searchable timezone menu

### 2. Build the Graphical LiveCD ISO Yourself
On any Arch Linux / IbashoOS x86_64 host with `archiso` installed:

```bash
sudo pacman -S --needed archiso base-devel
git clone https://github.com/Goblin-Inc/IbashoOS.git
cd IbashoOS
sudo bash iso/build-iso.sh ./out
```

The resulting ISO and `.sha256` checksum will be written to `./out/`.

### 3. Run the Automated Test Suites
```bash
make -C tools/ibasho-hw test                      # 51 mock hardware & laptop/UPS/GPU cases
make -C tools/ibasho-ctl test                     # 23 CLI, profile, reload & restore safety tests
sudo bash installer/tests/test_disk_guards.sh     # 16 loopback block-device Windows/EFI/size guard tests
```

---

## Project Structure

```text
ibasho-os/
├── tools/
│   ├── ibasho-hw/          # C11 hardware detector, form-factor & driver planner (51 tests)
│   └── ibasho-ctl/         # C11 system status, doctor, update, profile & rollback CLI (23 tests)
├── profiles/               # Modular official + AUR package lists (base, hyprland, apps, dev, gaming)
├── configs/
│   ├── hypr/               # Native Hyprland 0.57+ Lua config, session, wallpaper, hyprlock, hypridle
│   ├── quickshell/         # Unified Flow bar, System Tray, Launcher, Control Center, Power & OSD
│   ├── systemd-user/       # ibasho-shell.service auto-revive watchdog
│   ├── foot/ fish/ fastfetch/ fuzzel/ mako/ dolphin/ qt-gtk/ greetd/ system/
├── installer/
│   ├── lib/                # common.sh & disk.sh (lsblk -P parser, Windows/EFI/size guards)
│   ├── ibasho-install-wizard.sh
│   ├── ibasho-install.sh
│   ├── chroot-setup.sh
│   ├── setup-desktop.sh
│   ├── install-aur.sh
│   └── tests/              # Loopback block-device safety test suite (16 tests)
├── iso/                    # archiso Graphical LiveCD builder & live session files
├── scripts/                # VirtualBox dev/test helpers (vm-sync, setup-vm, audio switch)
└── docs/
    ├── assets/             # Washi-paper SVG banner
    └── screenshots/        # Showcase screenshots
```

---

## License

Released under the [MIT License](LICENSE).
