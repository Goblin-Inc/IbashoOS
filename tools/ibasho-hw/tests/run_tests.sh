#!/bin/sh
set -eu

BIN="${1:-./ibasho-hw}"
TMPDIR_ROOT="$(mktemp -d)"
trap 'rm -rf "$TMPDIR_ROOT"' EXIT

PASS=0
FAIL=0

assert_eq() {
    case_name="$1"
    key="$2"
    actual="$3"
    expected="$4"
    if [ "$actual" = "$expected" ]; then
        PASS=$((PASS + 1))
    else
        echo "  [FAIL] $case_name: $key expected='$expected' got='$actual'" >&2
        FAIL=$((FAIL + 1))
    fi
}

assert_contains() {
    case_name="$1"
    key="$2"
    haystack="$3"
    needle="$4"
    case "$haystack" in
        *"$needle"*)
            PASS=$((PASS + 1))
            ;;
        *)
            echo "  [FAIL] $case_name: $key expected to contain '$needle', got='$haystack'" >&2
            FAIL=$((FAIL + 1))
            ;;
    esac
}

assert_not_contains() {
    case_name="$1"
    key="$2"
    haystack="$3"
    needle="$4"
    case "$haystack" in
        *"$needle"*)
            echo "  [FAIL] $case_name: $key MUST NOT contain '$needle', got='$haystack'" >&2
            FAIL=$((FAIL + 1))
            ;;
        *)
            PASS=$((PASS + 1))
            ;;
    esac
}

make_fixture() {
    dir="$1"
    cpu_vendor="$2"
    cpu_model="$3"
    cores="$4"
    ram_kb="$5"
    dmi_vendor="$6"
    dmi_product="$7"
    flags="$8"

    mkdir -p "$dir/proc" "$dir/sys/class/dmi/id" "$dir/sys/bus/pci/devices"
    : > "$dir/proc/cpuinfo"
    i=0
    while [ "$i" -lt "$cores" ]; do
        cat >> "$dir/proc/cpuinfo" <<EOF
processor	: $i
vendor_id	: $cpu_vendor
model name	: $cpu_model
flags		: fpu vme de pse $flags

EOF
        i=$((i + 1))
    done

    printf "MemTotal:       %s kB\n" "$ram_kb" > "$dir/proc/meminfo"
    printf "%s\n" "$dmi_vendor" > "$dir/sys/class/dmi/id/sys_vendor"
    printf "%s\n" "$dmi_product" > "$dir/sys/class/dmi/id/product_name"
}

add_pci_dev() {
    dir="$1"
    slot="$2"
    class_hex="$3"
    vendor_hex="$4"
    device_hex="$5"
    boot_vga="$6"
    vram_bytes="${7:-}"

    dev="$dir/sys/bus/pci/devices/$slot"
    mkdir -p "$dev"
    printf "%s\n" "$class_hex" > "$dev/class"
    printf "%s\n" "$vendor_hex" > "$dev/vendor"
    printf "%s\n" "$device_hex" > "$dev/device"
    printf "%s\n" "$boot_vga" > "$dev/boot_vga"
    if [ -n "$vram_bytes" ]; then
        printf "%s\n" "$vram_bytes" > "$dev/mem_info_vram_total"
    fi
}

run_case() {
    name="$1"
    sysroot="$2"
    shift 2
    echo "-> Testing: $name"
    env_out="$("$BIN" --sysroot "$sysroot" --emit-env "$@")"
    eval "$env_out"
}

# ---------------------------------------------------------------------------
# Case 1 & 2: User's PC — Intel Core i5-6600 + NVIDIA GTX 960 2GB (+ iGPU)
# ---------------------------------------------------------------------------
F_GTX960="$TMPDIR_ROOT/gtx960"
make_fixture "$F_GTX960" "GenuineIntel" "Intel(R) Core(TM) i5-6600 CPU @ 3.30GHz" 4 16777216 \
    "ASUS" "All Series" "sse4_2 avx2"
add_pci_dev "$F_GTX960" "0000:00:02.0" "0x038000" "0x8086" "0x1912" "0"
add_pci_dev "$F_GTX960" "0000:01:00.0" "0x030000" "0x10de" "0x1401" "1"
# Non-GPU PCI device (network) to make sure filtering works
add_pci_dev "$F_GTX960" "0000:00:1f.6" "0x020000" "0x8086" "0x15b8" "0"

run_case "GTX960-auto (legacy-580)" "$F_GTX960" --nvidia-mode auto
assert_eq "GTX960-auto" "IBASHO_VM_TYPE" "$IBASHO_VM_TYPE" "bare-metal"
assert_eq "GTX960-auto" "IBASHO_FORM_FACTOR" "$IBASHO_FORM_FACTOR" "desktop"
assert_eq "GTX960-auto" "IBASHO_HAS_BATTERY" "$IBASHO_HAS_BATTERY" "0"
assert_eq "GTX960-auto" "IBASHO_CPU_VENDOR" "$IBASHO_CPU_VENDOR" "intel"
assert_eq "GTX960-auto" "IBASHO_MICROCODE_PKG" "$IBASHO_MICROCODE_PKG" "intel-ucode"
assert_eq "GTX960-auto" "IBASHO_GPU_PCI_ID" "$IBASHO_GPU_PCI_ID" "10de:1401"
assert_eq "GTX960-auto" "IBASHO_GPU_ARCH" "$IBASHO_GPU_ARCH" "nvidia-maxwell"
assert_eq "GTX960-auto" "IBASHO_GPU_STACK" "$IBASHO_GPU_STACK" "nvidia-legacy-580"
assert_eq "GTX960-auto" "IBASHO_BLOCK_NVIDIA_OPEN" "$IBASHO_BLOCK_NVIDIA_OPEN" "1"
assert_eq "GTX960-auto" "IBASHO_STRIP_KMS_HOOK" "$IBASHO_STRIP_KMS_HOOK" "1"
assert_eq "GTX960-auto" "IBASHO_HYPR_PROFILE" "$IBASHO_HYPR_PROFILE" "cozy-lite"
assert_eq "GTX960-auto" "IBASHO_ZRAM_ENABLE" "$IBASHO_ZRAM_ENABLE" "1"
assert_eq "GTX960-auto" "IBASHO_ZRAM_MB" "$IBASHO_ZRAM_MB" "8192"
assert_contains "GTX960-auto" "IBASHO_GPU_AUR_PKGS" "$IBASHO_GPU_AUR_PKGS" "nvidia-580xx-dkms"
assert_not_contains "GTX960-auto" "IBASHO_GPU_REPO_PKGS" "$IBASHO_GPU_REPO_PKGS" "nvidia-open"

run_case "GTX960-open (nouveau+NVK)" "$F_GTX960" --nvidia-mode open
assert_eq "GTX960-open" "IBASHO_GPU_STACK" "$IBASHO_GPU_STACK" "nvidia-nouveau-nvk"
assert_eq "GTX960-open" "IBASHO_BLOCK_NVIDIA_OPEN" "$IBASHO_BLOCK_NVIDIA_OPEN" "1"
assert_eq "GTX960-open" "IBASHO_STRIP_KMS_HOOK" "$IBASHO_STRIP_KMS_HOOK" "0"
assert_eq "GTX960-open" "IBASHO_GPU_AUR_PKGS" "$IBASHO_GPU_AUR_PKGS" ""
assert_eq "GTX960-open" "IBASHO_HYPR_PROFILE" "$IBASHO_HYPR_PROFILE" "cozy-lite"
assert_contains "GTX960-open" "IBASHO_GPU_REPO_PKGS" "$IBASHO_GPU_REPO_PKGS" "vulkan-nouveau"
assert_not_contains "GTX960-open" "IBASHO_GPU_REPO_PKGS" "$IBASHO_GPU_REPO_PKGS" "nvidia-open"

# ---------------------------------------------------------------------------
# Case 3: VirtualBox VMSVGA VM
# ---------------------------------------------------------------------------
F_VBOX="$TMPDIR_ROOT/vbox"
make_fixture "$F_VBOX" "GenuineIntel" "Intel(R) Core(TM) i5-6600 CPU @ 3.30GHz" 3 6291456 \
    "innotek GmbH" "VirtualBox" "sse4_2 hypervisor"
add_pci_dev "$F_VBOX" "0000:00:02.0" "0x030000" "0x15ad" "0x0405" "1"

run_case "VirtualBox-VMSVGA" "$F_VBOX" --nvidia-mode auto
assert_eq "VBox" "IBASHO_VM_TYPE" "$IBASHO_VM_TYPE" "virtualbox"
assert_eq "VBox" "IBASHO_FORM_FACTOR" "$IBASHO_FORM_FACTOR" "desktop"
assert_eq "VBox" "IBASHO_GPU_STACK" "$IBASHO_GPU_STACK" "vm-mesa"
assert_eq "VBox" "IBASHO_HYPR_PROFILE" "$IBASHO_HYPR_PROFILE" "vm-safe"
assert_eq "VBox" "IBASHO_MICROCODE_PKG" "$IBASHO_MICROCODE_PKG" ""
assert_contains "VBox" "IBASHO_GPU_REPO_PKGS" "$IBASHO_GPU_REPO_PKGS" "virtualbox-guest-utils"

# ---------------------------------------------------------------------------
# Case 4: Modern NVIDIA RTX 3060 + AMD Ryzen + 32GB RAM
# ---------------------------------------------------------------------------
F_RTX="$TMPDIR_ROOT/rtx3060"
make_fixture "$F_RTX" "AuthenticAMD" "AMD Ryzen 5 5600X 6-Core Processor" 12 33554432 \
    "MSI" "MS-7C56" "avx2"
add_pci_dev "$F_RTX" "0000:08:00.0" "0x030000" "0x10de" "0x2504" "1"

run_case "RTX3060-auto (nvidia-open)" "$F_RTX" --nvidia-mode auto
assert_eq "RTX3060" "IBASHO_GPU_ARCH" "$IBASHO_GPU_ARCH" "nvidia-turing-plus"
assert_eq "RTX3060" "IBASHO_GPU_STACK" "$IBASHO_GPU_STACK" "nvidia-open-dkms"
assert_eq "RTX3060" "IBASHO_BLOCK_NVIDIA_OPEN" "$IBASHO_BLOCK_NVIDIA_OPEN" "0"
assert_eq "RTX3060" "IBASHO_HYPR_PROFILE" "$IBASHO_HYPR_PROFILE" "cozy-full"
assert_eq "RTX3060" "IBASHO_MICROCODE_PKG" "$IBASHO_MICROCODE_PKG" "amd-ucode"
assert_eq "RTX3060" "IBASHO_ZRAM_ENABLE" "$IBASHO_ZRAM_ENABLE" "0"
assert_contains "RTX3060" "IBASHO_GPU_REPO_PKGS" "$IBASHO_GPU_REPO_PKGS" "nvidia-open-dkms"

# ---------------------------------------------------------------------------
# Case 5: AMD Radeon RX 6600 (8 GB VRAM via sysfs)
# ---------------------------------------------------------------------------
F_AMD="$TMPDIR_ROOT/amd"
make_fixture "$F_AMD" "AuthenticAMD" "AMD Ryzen 7 5800X" 16 16777216 \
    "Gigabyte" "B550" "avx2"
add_pci_dev "$F_AMD" "0000:03:00.0" "0x030000" "0x1002" "0x73ff" "1" "8589934592"

run_case "AMD-RX6600" "$F_AMD"
assert_eq "AMD" "IBASHO_GPU_STACK" "$IBASHO_GPU_STACK" "amd-mesa"
assert_eq "AMD" "IBASHO_HYPR_PROFILE" "$IBASHO_HYPR_PROFILE" "cozy-full"
assert_eq "AMD" "IBASHO_GPU_VRAM_MB" "$IBASHO_GPU_VRAM_MB" "8192"
assert_contains "AMD" "IBASHO_GPU_REPO_PKGS" "$IBASHO_GPU_REPO_PKGS" "vulkan-radeon"

# ---------------------------------------------------------------------------
# Case 6: Laptop — AMD Ryzen 3 7120U (chassis=10, ACPI BAT0, amdgpu_bl0)
# ---------------------------------------------------------------------------
F_LAPTOP="$TMPDIR_ROOT/laptop_7120u"
make_fixture "$F_LAPTOP" "AuthenticAMD" "AMD Ryzen 3 7120U with Radeon Graphics" 4 8388608 \
    "LENOVO" "82VG" "avx2"
printf "10\n" > "$F_LAPTOP/sys/class/dmi/id/chassis_type"
mkdir -p "$F_LAPTOP/sys/class/power_supply/BAT0" "$F_LAPTOP/sys/class/power_supply/AC" \
         "$F_LAPTOP/sys/class/backlight/amdgpu_bl0"
printf "Battery\n" > "$F_LAPTOP/sys/class/power_supply/BAT0/type"
printf "System\n"  > "$F_LAPTOP/sys/class/power_supply/BAT0/scope"
printf "Mains\n"   > "$F_LAPTOP/sys/class/power_supply/AC/type"
add_pci_dev "$F_LAPTOP" "0000:03:00.0" "0x030000" "0x1002" "0x1506" "1"

run_case "Laptop-AMD-7120U" "$F_LAPTOP"
assert_eq "Laptop7120U" "IBASHO_VM_TYPE" "$IBASHO_VM_TYPE" "bare-metal"
assert_eq "Laptop7120U" "IBASHO_FORM_FACTOR" "$IBASHO_FORM_FACTOR" "laptop"
assert_eq "Laptop7120U" "IBASHO_HAS_BATTERY" "$IBASHO_HAS_BATTERY" "1"
assert_eq "Laptop7120U" "IBASHO_HAS_BACKLIGHT" "$IBASHO_HAS_BACKLIGHT" "1"
assert_eq "Laptop7120U" "IBASHO_GPU_STACK" "$IBASHO_GPU_STACK" "amd-mesa"
assert_eq "Laptop7120U" "IBASHO_MICROCODE_PKG" "$IBASHO_MICROCODE_PKG" "amd-ucode"

# ---------------------------------------------------------------------------
# Case 7: Desktop PC with USB HID UPS + Logitech Wireless Mouse (MUST stay desktop!)
# ---------------------------------------------------------------------------
F_UPS="$TMPDIR_ROOT/desktop_ups"
make_fixture "$F_UPS" "GenuineIntel" "Intel(R) Core(TM) i5-6600 CPU @ 3.30GHz" 4 16777216 \
    "ASUS" "All Series" "sse4_2 avx2"
printf "3\n" > "$F_UPS/sys/class/dmi/id/chassis_type"
mkdir -p "$F_UPS/sys/class/power_supply/hid-0003:051D:0002/device" \
         "$F_UPS/sys/class/power_supply/BAT_UPS" \
         "$F_UPS/sys/class/power_supply/hidpp_battery_0"
# USB HID APC UPS
printf "Battery\n" > "$F_UPS/sys/class/power_supply/hid-0003:051D:0002/type"
printf "Back-UPS ES 700G\n" > "$F_UPS/sys/class/power_supply/hid-0003:051D:0002/model_name"
printf "DRIVER=usbhid\n" > "$F_UPS/sys/class/power_supply/hid-0003:051D:0002/device/uevent"
# Non-HID named UPS
printf "Battery\n" > "$F_UPS/sys/class/power_supply/BAT_UPS/type"
printf "Smart-UPS 1000\n" > "$F_UPS/sys/class/power_supply/BAT_UPS/model_name"
# Logitech wireless mouse battery
printf "Battery\n" > "$F_UPS/sys/class/power_supply/hidpp_battery_0/type"
printf "Device\n"  > "$F_UPS/sys/class/power_supply/hidpp_battery_0/scope"
add_pci_dev "$F_UPS" "0000:01:00.0" "0x030000" "0x10de" "0x1401" "1"

run_case "Desktop-with-UPS-and-Mouse" "$F_UPS"
assert_eq "DesktopUPS" "IBASHO_FORM_FACTOR" "$IBASHO_FORM_FACTOR" "desktop"
assert_eq "DesktopUPS" "IBASHO_HAS_BATTERY" "$IBASHO_HAS_BATTERY" "0"
assert_eq "DesktopUPS" "IBASHO_HAS_BACKLIGHT" "$IBASHO_HAS_BACKLIGHT" "0"

# ---------------------------------------------------------------------------
# Case 8: Laptop with buggy BIOS DMI (chassis=3) + ACPI BAT0 + internal backlight
# ---------------------------------------------------------------------------
F_QUIRK="$TMPDIR_ROOT/laptop_buggy_dmi"
make_fixture "$F_QUIRK" "AuthenticAMD" "AMD Ryzen 3 7120U" 4 8388608 "OEM" "Notebook" "avx2"
printf "3\n" > "$F_QUIRK/sys/class/dmi/id/chassis_type"
mkdir -p "$F_QUIRK/sys/class/power_supply/BAT0" "$F_QUIRK/sys/class/backlight/amdgpu_bl0"
printf "Battery\n" > "$F_QUIRK/sys/class/power_supply/BAT0/type"
add_pci_dev "$F_QUIRK" "0000:03:00.0" "0x030000" "0x1002" "0x1506" "1"

run_case "Laptop-Buggy-DMI-Fallback" "$F_QUIRK"
assert_eq "LaptopBuggyDMI" "IBASHO_FORM_FACTOR" "$IBASHO_FORM_FACTOR" "laptop"
assert_eq "LaptopBuggyDMI" "IBASHO_HAS_BATTERY" "$IBASHO_HAS_BATTERY" "1"
assert_eq "LaptopBuggyDMI" "IBASHO_HAS_BACKLIGHT" "$IBASHO_HAS_BACKLIGHT" "1"

echo ""
echo "Results: $PASS passed, $FAIL failed."
[ "$FAIL" -eq 0 ]
