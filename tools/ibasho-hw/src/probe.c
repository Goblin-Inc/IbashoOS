#include "ibasho_hw.h"

#include <ctype.h>
#include <dirent.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void trim_whitespace(char *s) {
    if (!s) return;
    size_t len = strlen(s);
    while (len > 0 && isspace((unsigned char)s[len - 1])) {
        s[--len] = '\0';
    }
    char *start = s;
    while (*start && isspace((unsigned char)*start)) {
        ++start;
    }
    if (start != s) {
        memmove(s, start, strlen(start) + 1);
    }
}

static bool str_icontains(const char *haystack, const char *needle) {
    if (!haystack || !needle || !*needle) return false;
    size_t nlen = strlen(needle);
    for (const char *p = haystack; *p; ++p) {
        size_t i = 0;
        while (i < nlen && p[i] &&
               tolower((unsigned char)p[i]) == tolower((unsigned char)needle[i])) {
            ++i;
        }
        if (i == nlen) return true;
    }
    return false;
}

static int read_first_line(const char *path, char *buf, size_t buf_size) {
    FILE *f = fopen(path, "r");
    if (!f) return -1;
    if (!fgets(buf, (int)buf_size, f)) {
        fclose(f);
        return -1;
    }
    fclose(f);
    trim_whitespace(buf);
    return 0;
}

static int read_hex_u32(const char *path, uint32_t *out) {
    char buf[64];
    if (read_first_line(path, buf, sizeof(buf)) != 0) return -1;
    char *end = NULL;
    unsigned long val = strtoul(buf, &end, 0);
    if (end == buf) return -1;
    *out = (uint32_t)val;
    return 0;
}

static int read_u64(const char *path, uint64_t *out) {
    char buf[64];
    if (read_first_line(path, buf, sizeof(buf)) != 0) return -1;
    char *end = NULL;
    unsigned long long val = strtoull(buf, &end, 10);
    if (end == buf) return -1;
    *out = (uint64_t)val;
    return 0;
}

static void build_path(const char *sysroot, const char *rel, char *out, size_t out_size) {
    if (sysroot && sysroot[0] != '\0') {
        size_t rlen = strlen(sysroot);
        while (rlen > 0 && sysroot[rlen - 1] == '/') {
            --rlen;
        }
        snprintf(out, out_size, "%.*s%s", (int)rlen, sysroot, rel);
    } else {
        snprintf(out, out_size, "%s", rel);
    }
}

static void probe_cpu(const char *sysroot, ib_hw_profile_t *hw, bool *has_hypervisor_flag) {
    char path[512];
    build_path(sysroot, "/proc/cpuinfo", path, sizeof(path));

    FILE *f = fopen(path, "r");
    if (!f) return;

    char line[512];
    while (fgets(line, sizeof(line), f)) {
        if (strncmp(line, "processor", 9) == 0) {
            hw->cpu_cores++;
        } else if (strncmp(line, "vendor_id", 9) == 0 && hw->cpu_vendor == IB_CPU_UNKNOWN) {
            char *colon = strchr(line, ':');
            if (colon) {
                char *val = colon + 1;
                trim_whitespace(val);
                if (strcmp(val, "GenuineIntel") == 0) {
                    hw->cpu_vendor = IB_CPU_INTEL;
                } else if (strcmp(val, "AuthenticAMD") == 0) {
                    hw->cpu_vendor = IB_CPU_AMD;
                }
            }
        } else if (strncmp(line, "model name", 10) == 0 && hw->cpu_model[0] == '\0') {
            char *colon = strchr(line, ':');
            if (colon) {
                char *val = colon + 1;
                trim_whitespace(val);
                snprintf(hw->cpu_model, sizeof(hw->cpu_model), "%s", val);
            }
        } else if (strncmp(line, "flags", 5) == 0) {
            if (str_icontains(line, " hypervisor")) {
                *has_hypervisor_flag = true;
            }
        }
    }

    fclose(f);
}

static void probe_mem(const char *sysroot, ib_hw_profile_t *hw) {
    char path[512];
    build_path(sysroot, "/proc/meminfo", path, sizeof(path));

    FILE *f = fopen(path, "r");
    if (!f) return;

    char line[256];
    while (fgets(line, sizeof(line), f)) {
        if (strncmp(line, "MemTotal:", 9) == 0) {
            unsigned long long kb = 0;
            if (sscanf(line + 9, "%llu", &kb) == 1) {
                hw->ram_total_mb = (uint32_t)((kb + 512ULL) / 1024ULL);
            }
            break;
        }
    }

    fclose(f);
}

static void probe_dmi_and_vm(const char *sysroot, ib_hw_profile_t *hw, bool has_hypervisor_flag) {
    char path[512];

    build_path(sysroot, "/sys/class/dmi/id/sys_vendor", path, sizeof(path));
    read_first_line(path, hw->dmi_vendor, sizeof(hw->dmi_vendor));

    build_path(sysroot, "/sys/class/dmi/id/product_name", path, sizeof(path));
    read_first_line(path, hw->dmi_product, sizeof(hw->dmi_product));

    uint64_t chassis_val = 0;
    build_path(sysroot, "/sys/class/dmi/id/chassis_type", path, sizeof(path));
    if (read_u64(path, &chassis_val) == 0 && chassis_val <= 255ULL) {
        hw->dmi_chassis_type = (int)chassis_val;
    }

    if (str_icontains(hw->dmi_vendor, "innotek") ||
        str_icontains(hw->dmi_vendor, "Oracle") ||
        str_icontains(hw->dmi_product, "VirtualBox")) {
        hw->vm_type = IB_VM_VIRTUALBOX;
    } else if (str_icontains(hw->dmi_vendor, "VMware") ||
               str_icontains(hw->dmi_product, "VMware")) {
        hw->vm_type = IB_VM_VMWARE;
    } else if (str_icontains(hw->dmi_vendor, "QEMU") ||
               str_icontains(hw->dmi_product, "Standard PC") ||
               str_icontains(hw->dmi_product, "KVM") ||
               str_icontains(hw->dmi_vendor, "Bochs")) {
        hw->vm_type = IB_VM_QEMU;
    } else if (str_icontains(hw->dmi_vendor, "Microsoft Corporation") &&
               str_icontains(hw->dmi_product, "Virtual Machine")) {
        hw->vm_type = IB_VM_HYPERV;
    } else if (has_hypervisor_flag) {
        hw->vm_type = IB_VM_GENERIC;
    } else {
        hw->vm_type = IB_VM_NONE;
    }
}

static void probe_pci_gpus(const char *sysroot, ib_hw_profile_t *hw) {
    char dir_path[512];
    build_path(sysroot, "/sys/bus/pci/devices", dir_path, sizeof(dir_path));

    DIR *d = opendir(dir_path);
    if (!d) return;

    struct dirent *ent;
    while ((ent = readdir(d)) != NULL) {
        if (ent->d_name[0] == '.') continue;
        if (hw->gpu_count >= IB_MAX_GPUS) break;

        char dev_dir[1024];
        int n = snprintf(dev_dir, sizeof(dev_dir), "%s/%s", dir_path, ent->d_name);
        if (n < 0 || (size_t)n >= sizeof(dev_dir)) continue;

        char fpath[1088];
        uint32_t pci_class = 0;
        n = snprintf(fpath, sizeof(fpath), "%s/class", dev_dir);
        if (n < 0 || (size_t)n >= sizeof(fpath)) continue;
        if (read_hex_u32(fpath, &pci_class) != 0) continue;

        /* PCI base class 0x03 = Display controller (VGA / 3D / Display) */
        if (((pci_class >> 16) & 0xFFU) != 0x03U) continue;

        uint32_t vendor_u32 = 0, device_u32 = 0;
        snprintf(fpath, sizeof(fpath), "%s/vendor", dev_dir);
        if (read_hex_u32(fpath, &vendor_u32) != 0) continue;

        snprintf(fpath, sizeof(fpath), "%s/device", dev_dir);
        if (read_hex_u32(fpath, &device_u32) != 0) continue;

        ib_gpu_info_t *g = &hw->gpus[hw->gpu_count];
        memset(g, 0, sizeof(*g));
        snprintf(g->slot, sizeof(g->slot), "%.*s", (int)(sizeof(g->slot) - 1), ent->d_name);
        g->vendor_id = (uint16_t)(vendor_u32 & 0xFFFFU);
        g->device_id = (uint16_t)(device_u32 & 0xFFFFU);
        g->pci_class = pci_class;
        g->vendor = ib_pci_classify_vendor(g->vendor_id);
        g->arch = ib_pci_classify_arch(g->vendor_id, g->device_id);
        snprintf(g->model, sizeof(g->model), "%s",
                 ib_pci_lookup_name(g->vendor_id, g->device_id));

        uint32_t boot_vga = 0;
        snprintf(fpath, sizeof(fpath), "%s/boot_vga", dev_dir);
        if (read_hex_u32(fpath, &boot_vga) == 0 && boot_vga == 1) {
            g->is_boot_vga = true;
        }

        uint64_t vram_bytes = 0;
        snprintf(fpath, sizeof(fpath), "%s/mem_info_vram_total", dev_dir);
        if (read_u64(fpath, &vram_bytes) == 0 && vram_bytes > 0) {
            g->vram_mb = (uint32_t)(vram_bytes / (1024ULL * 1024ULL));
        } else {
            g->vram_mb = ib_pci_default_vram_mb(g->vendor_id, g->device_id);
        }

        /* Secondary VM check if DMI was stripped but a virtual PCI GPU is present */
        if (g->vendor == IB_GPU_VENDOR_VIRTUAL && hw->vm_type == IB_VM_NONE) {
            if (g->vendor_id == 0x80ee) hw->vm_type = IB_VM_VIRTUALBOX;
            else if (g->vendor_id == 0x15ad) hw->vm_type = IB_VM_VMWARE;
            else if (g->vendor_id == 0x1af4 || g->vendor_id == 0x1b36 || g->vendor_id == 0x1234) {
                hw->vm_type = IB_VM_QEMU;
            } else {
                hw->vm_type = IB_VM_GENERIC;
            }
        }

        hw->gpu_count++;
    }

    closedir(d);

    /* Choose primary GPU: prefer discrete NVIDIA/AMD (especially boot_vga), then Intel, then virtual */
    hw->primary_gpu_idx = -1;
    int best_score = -1;
    for (int i = 0; i < hw->gpu_count; ++i) {
        const ib_gpu_info_t *g = &hw->gpus[i];
        int score = 0;
        if (g->vendor == IB_GPU_VENDOR_NVIDIA || g->vendor == IB_GPU_VENDOR_AMD) score += 30;
        else if (g->vendor == IB_GPU_VENDOR_INTEL) score += 20;
        else if (g->vendor == IB_GPU_VENDOR_VIRTUAL) score += 10;
        if (g->is_boot_vga) score += 5;
        if (score > best_score) {
            best_score = score;
            hw->primary_gpu_idx = i;
        }
    }
}

static bool is_laptop_chassis(int chassis_type) {
    switch (chassis_type) {
        case 8:   /* Portable */
        case 9:   /* Laptop */
        case 10:  /* Notebook */
        case 11:  /* Hand Held */
        case 14:  /* Sub Notebook */
        case 30:  /* Tablet */
        case 31:  /* Convertible */
        case 32:  /* Detachable */
            return true;
        default:
            return false;
    }
}

static bool is_desktop_chassis(int chassis_type) {
    switch (chassis_type) {
        case 3:   /* Desktop */
        case 4:   /* Low Profile Desktop */
        case 5:   /* Pizza Box */
        case 6:   /* Mini Tower */
        case 7:   /* Tower */
        case 13:  /* All in One */
        case 15:  /* Space-saving */
        case 17:  /* Main Server Chassis */
        case 23:  /* Rack Mount Chassis */
        case 24:  /* Sealed-case PC */
        case 35:  /* Mini PC */
        case 36:  /* Stick PC */
            return true;
        default:
            return false;
    }
}

static bool str_istarts_with(const char *s, const char *prefix) {
    if (!s || !prefix) return false;
    while (*prefix) {
        if (!*s || tolower((unsigned char)*s) != tolower((unsigned char)*prefix)) {
            return false;
        }
        ++s;
        ++prefix;
    }
    return true;
}

static bool file_contains_any_ci(const char *path, const char *const *needles, size_t count) {
    FILE *f = fopen(path, "r");
    if (!f) return false;
    char line[512];
    bool matched = false;
    while (fgets(line, sizeof(line), f)) {
        for (size_t i = 0; i < count; ++i) {
            if (str_icontains(line, needles[i])) {
                matched = true;
                break;
            }
        }
        if (matched) break;
    }
    fclose(f);
    return matched;
}

static bool is_peripheral_or_ups_supply(const char *name, const char *dev_dir) {
    /* Reject HID peripherals (mice, keyboards, controllers) and explicit UPS nodes by name */
    if (str_istarts_with(name, "hid") ||
        str_icontains(name, "ups") ||
        str_icontains(name, "wacom") ||
        str_icontains(name, "controller") ||
        str_icontains(name, "mouse") ||
        str_icontains(name, "keyboard") ||
        str_icontains(name, "headset")) {
        return true;
    }

    char fpath[1088];
    char val[128];

    /* Check scope file: "Device" means peripheral battery (mouse/gamepad/BT), not laptop system battery */
    int n = snprintf(fpath, sizeof(fpath), "%s/scope", dev_dir);
    if (n > 0 && (size_t)n < sizeof(fpath) && read_first_line(fpath, val, sizeof(val)) == 0) {
        if (str_icontains(val, "device")) {
            return true;
        }
    }

    /* Check model_name & manufacturer for common UPS markers */
    static const char *const ups_models[] = {
        "ups", "back-ups", "smart-ups", "cyberpower", "eaton", "tripp lite",
        "american power conversion", "powercom", "ippon", "mustek"
    };
    n = snprintf(fpath, sizeof(fpath), "%s/model_name", dev_dir);
    if (n > 0 && (size_t)n < sizeof(fpath) && read_first_line(fpath, val, sizeof(val)) == 0) {
        for (size_t i = 0; i < sizeof(ups_models) / sizeof(ups_models[0]); ++i) {
            if (str_icontains(val, ups_models[i])) return true;
        }
    }
    n = snprintf(fpath, sizeof(fpath), "%s/manufacturer", dev_dir);
    if (n > 0 && (size_t)n < sizeof(fpath) && read_first_line(fpath, val, sizeof(val)) == 0) {
        if (str_icontains(val, "american power conversion") ||
            str_icontains(val, "cyberpower") ||
            str_icontains(val, "eaton") ||
            str_icontains(val, "tripp lite") ||
            str_icontains(val, "apc")) {
            return true;
        }
    }

    /* Check uevent for Device scope or UPS type */
    static const char *const bad_uevent[] = {
        "POWER_SUPPLY_SCOPE=Device",
        "POWER_SUPPLY_TYPE=UPS"
    };
    n = snprintf(fpath, sizeof(fpath), "%s/uevent", dev_dir);
    if (n > 0 && (size_t)n < sizeof(fpath) &&
        file_contains_any_ci(fpath, bad_uevent, sizeof(bad_uevent) / sizeof(bad_uevent[0]))) {
        return true;
    }

    /* Check parent device/uevent for USB/HID drivers (USB UPSes & HID devices) */
    static const char *const hid_drivers[] = {
        "DRIVER=usbhid",
        "DRIVER=hid-generic",
        "DRIVER=hid-",
        "HID_NAME="
    };
    n = snprintf(fpath, sizeof(fpath), "%s/device/uevent", dev_dir);
    if (n > 0 && (size_t)n < sizeof(fpath) &&
        file_contains_any_ci(fpath, hid_drivers, sizeof(hid_drivers) / sizeof(hid_drivers[0]))) {
        return true;
    }

    return false;
}

static void probe_power_and_form_factor(const char *sysroot, ib_hw_profile_t *hw) {
    char dir_path[512];

    /* 1. Scan /sys/class/power_supply for genuine system batteries (ignoring UPS & HID devices) */
    build_path(sysroot, "/sys/class/power_supply", dir_path, sizeof(dir_path));
    DIR *d = opendir(dir_path);
    if (d) {
        struct dirent *ent;
        while ((ent = readdir(d)) != NULL) {
            if (ent->d_name[0] == '.') continue;

            char dev_dir[1024];
            int n = snprintf(dev_dir, sizeof(dev_dir), "%s/%s", dir_path, ent->d_name);
            if (n < 0 || (size_t)n >= sizeof(dev_dir)) continue;

            char fpath[1088];
            char type_buf[64];
            n = snprintf(fpath, sizeof(fpath), "%s/type", dev_dir);
            if (n < 0 || (size_t)n >= sizeof(fpath)) continue;
            if (read_first_line(fpath, type_buf, sizeof(type_buf)) != 0) continue;

            if (strcmp(type_buf, "Battery") != 0) continue;
            if (is_peripheral_or_ups_supply(ent->d_name, dev_dir)) continue;

            hw->has_system_battery = true;
            break;
        }
        closedir(d);
    }

    /* 2. Scan /sys/class/backlight for an internal laptop panel backlight */
    build_path(sysroot, "/sys/class/backlight", dir_path, sizeof(dir_path));
    d = opendir(dir_path);
    if (d) {
        struct dirent *ent;
        while ((ent = readdir(d)) != NULL) {
            if (ent->d_name[0] == '.') continue;
            hw->has_backlight = true;
            break;
        }
        closedir(d);
    }

    /* 3. Classify desktop vs laptop safely across VMs, desktops with UPS, and laptops with buggy DMI */
    if (hw->vm_type != IB_VM_NONE) {
        hw->form_factor = (is_laptop_chassis(hw->dmi_chassis_type) && hw->has_system_battery)
                              ? IB_FORM_LAPTOP
                              : IB_FORM_DESKTOP;
    } else if (is_laptop_chassis(hw->dmi_chassis_type)) {
        hw->form_factor = IB_FORM_LAPTOP;
    } else if (hw->has_system_battery && !is_desktop_chassis(hw->dmi_chassis_type)) {
        hw->form_factor = IB_FORM_LAPTOP;
    } else if (hw->has_system_battery && hw->has_backlight) {
        hw->form_factor = IB_FORM_LAPTOP;
    } else {
        hw->form_factor = IB_FORM_DESKTOP;
    }
}

int ib_probe_hardware(const char *sysroot, ib_hw_profile_t *out) {
    if (!out) return -1;
    memset(out, 0, sizeof(*out));
    out->primary_gpu_idx = -1;

    bool has_hypervisor_flag = false;
    probe_cpu(sysroot, out, &has_hypervisor_flag);
    probe_mem(sysroot, out);
    probe_dmi_and_vm(sysroot, out, has_hypervisor_flag);
    probe_pci_gpus(sysroot, out);
    probe_power_and_form_factor(sysroot, out);

    if (out->cpu_model[0] == '\0') {
        snprintf(out->cpu_model, sizeof(out->cpu_model), "Unknown CPU");
    }
    return 0;
}
