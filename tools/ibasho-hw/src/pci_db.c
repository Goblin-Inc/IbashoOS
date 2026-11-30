#include "ibasho_hw.h"

#include <stddef.h>

typedef struct {
    uint16_t vendor_id;
    uint16_t device_id;
    const char *name;
    uint32_t default_vram_mb;
} pci_known_gpu_t;

static const pci_known_gpu_t k_known_gpus[] = {
    /* Virtual GPUs */
    { 0x15ad, 0x0405, "VMware SVGA II Adapter (VMSVGA)", 128 },
    { 0x80ee, 0xbeef, "VirtualBox Graphics Adapter (VBoxVGA)", 128 },
    { 0x1af4, 0x1050, "Red Hat VirtIO GPU (QEMU/KVM)", 256 },
    { 0x1b36, 0x0100, "Red Hat QXL Paravirtual GPU", 128 },
    { 0x1234, 0x1111, "QEMU Standard VGA (Bochs)", 64 },

    /* NVIDIA Maxwell (GM10x / GM20x) - legacy 580xx or Nouveau/NVK ONLY */
    { 0x10de, 0x1380, "NVIDIA GeForce GTX 750 Ti (GM107 Maxwell)", 2048 },
    { 0x10de, 0x1381, "NVIDIA GeForce GTX 750 (GM107 Maxwell)", 2048 },
    { 0x10de, 0x13c0, "NVIDIA GeForce GTX 980 (GM204 Maxwell)", 4096 },
    { 0x10de, 0x13c2, "NVIDIA GeForce GTX 970 (GM204 Maxwell)", 4096 },
    { 0x10de, 0x1401, "NVIDIA GeForce GTX 960 (GM206 Maxwell)", 2048 },
    { 0x10de, 0x1402, "NVIDIA GeForce GTX 950 (GM206 Maxwell)", 2048 },
    { 0x10de, 0x1406, "NVIDIA GeForce GTX 960 OEM (GM206 Maxwell)", 2048 },
    { 0x10de, 0x17c2, "NVIDIA GeForce GTX TITAN X (GM200 Maxwell)", 12288 },
    { 0x10de, 0x17c8, "NVIDIA GeForce GTX 980 Ti (GM200 Maxwell)", 6144 },

    /* NVIDIA Pascal (GP10x) - legacy 580xx or Nouveau/NVK ONLY */
    { 0x10de, 0x1b06, "NVIDIA GeForce GTX 1080 Ti (GP102 Pascal)", 11264 },
    { 0x10de, 0x1b80, "NVIDIA GeForce GTX 1080 (GP104 Pascal)", 8192 },
    { 0x10de, 0x1b81, "NVIDIA GeForce GTX 1070 (GP104 Pascal)", 8192 },
    { 0x10de, 0x1c02, "NVIDIA GeForce GTX 1060 3GB (GP106 Pascal)", 3072 },
    { 0x10de, 0x1c03, "NVIDIA GeForce GTX 1060 6GB (GP106 Pascal)", 6144 },
    { 0x10de, 0x1c81, "NVIDIA GeForce GTX 1050 (GP107 Pascal)", 2048 },
    { 0x10de, 0x1c82, "NVIDIA GeForce GTX 1050 Ti (GP107 Pascal)", 4096 },
    { 0x10de, 0x1d01, "NVIDIA GeForce GT 1030 (GP108 Pascal)", 2048 },

    /* NVIDIA Turing / Ampere / Ada (supports nvidia-open-dkms) */
    { 0x10de, 0x1f08, "NVIDIA GeForce RTX 2060 (TU106 Turing)", 6144 },
    { 0x10de, 0x2184, "NVIDIA GeForce GTX 1660 (TU116 Turing)", 6144 },
    { 0x10de, 0x2504, "NVIDIA GeForce RTX 3060 (GA106 Ampere)", 12288 },
    { 0x10de, 0x2484, "NVIDIA GeForce RTX 3070 (GA104 Ampere)", 8192 },
    { 0x10de, 0x2882, "NVIDIA GeForce RTX 4060 (AD107 Ada)", 8192 },

    /* Common AMD Radeon */
    { 0x1002, 0x67df, "AMD Radeon RX 470/480/570/580 (Polaris)", 8192 },
    { 0x1002, 0x73ff, "AMD Radeon RX 6600/6600 XT (RDNA 2)", 8192 },
    { 0x1002, 0x7480, "AMD Radeon RX 7600 (RDNA 3)", 8192 },

    /* Common Intel */
    { 0x8086, 0x1912, "Intel HD Graphics 530 (Skylake)", 1024 },
    { 0x8086, 0x3e92, "Intel UHD Graphics 630 (Coffee Lake)", 1024 },
    { 0x8086, 0x56a0, "Intel Arc A770 (Alchemist)", 16384 }
};

ib_gpu_vendor_t ib_pci_classify_vendor(uint16_t vendor_id) {
    switch (vendor_id) {
        case 0x10de: return IB_GPU_VENDOR_NVIDIA;
        case 0x1002: return IB_GPU_VENDOR_AMD;
        case 0x8086: return IB_GPU_VENDOR_INTEL;
        case 0x15ad: /* VMware / VirtualBox VMSVGA */
        case 0x80ee: /* VirtualBox VBoxVGA */
        case 0x1af4: /* VirtIO */
        case 0x1b36: /* Red Hat QXL */
        case 0x1234: /* QEMU Bochs VGA */
        case 0x1414: /* Microsoft Hyper-V */
            return IB_GPU_VENDOR_VIRTUAL;
        default:
            return IB_GPU_VENDOR_UNKNOWN;
    }
}

ib_gpu_arch_t ib_pci_classify_arch(uint16_t vendor_id, uint16_t device_id) {
    ib_gpu_vendor_t vendor = ib_pci_classify_vendor(vendor_id);

    if (vendor == IB_GPU_VENDOR_VIRTUAL) {
        return IB_GPU_ARCH_VIRTUAL;
    }
    if (vendor == IB_GPU_VENDOR_AMD) {
        return IB_GPU_ARCH_AMD_RADEON;
    }
    if (vendor == IB_GPU_VENDOR_INTEL) {
        return IB_GPU_ARCH_INTEL_GRAPHICS;
    }
    if (vendor != IB_GPU_VENDOR_NVIDIA) {
        return IB_GPU_ARCH_UNKNOWN;
    }

    /*
     * NVIDIA PCI Device ID architecture ranges:
     *   - < 0x1340                  : Tesla / Fermi / Kepler (unsupported by 580xx)
     *   - 0x1340..0x143f, 0x17c0..0x17ff : Maxwell (GM10x / GM20x, incl. GTX 960 = 0x1401)
     *   - 0x15f0..0x15ff, 0x1b00..0x1d7f : Pascal (GP10x, GTX 10xx)
     *   - 0x1d80..0x1dff            : Volta (GV100)
     *   - >= 0x1e00                 : Turing / Ampere / Ada / Blackwell (supports nvidia-open)
     */
    if (device_id < 0x1340) {
        return IB_GPU_ARCH_NVIDIA_LEGACY_OLD;
    }
    if ((device_id >= 0x1340 && device_id <= 0x143f) ||
        (device_id >= 0x17c0 && device_id <= 0x17ff)) {
        return IB_GPU_ARCH_NVIDIA_MAXWELL;
    }
    if ((device_id >= 0x15f0 && device_id <= 0x15ff) ||
        (device_id >= 0x1b00 && device_id <= 0x1d7f)) {
        return IB_GPU_ARCH_NVIDIA_PASCAL;
    }
    if (device_id >= 0x1d80 && device_id <= 0x1dff) {
        return IB_GPU_ARCH_NVIDIA_VOLTA;
    }
    if (device_id >= 0x1e00) {
        return IB_GPU_ARCH_NVIDIA_TURING_PLUS;
    }

    return IB_GPU_ARCH_UNKNOWN;
}

const char *ib_pci_lookup_name(uint16_t vendor_id, uint16_t device_id) {
    size_t count = sizeof(k_known_gpus) / sizeof(k_known_gpus[0]);
    for (size_t i = 0; i < count; ++i) {
        if (k_known_gpus[i].vendor_id == vendor_id &&
            k_known_gpus[i].device_id == device_id) {
            return k_known_gpus[i].name;
        }
    }

    ib_gpu_arch_t arch = ib_pci_classify_arch(vendor_id, device_id);
    switch (arch) {
        case IB_GPU_ARCH_NVIDIA_MAXWELL:     return "NVIDIA GeForce/Quadro (Maxwell)";
        case IB_GPU_ARCH_NVIDIA_PASCAL:      return "NVIDIA GeForce/Quadro (Pascal)";
        case IB_GPU_ARCH_NVIDIA_VOLTA:       return "NVIDIA GPU (Volta)";
        case IB_GPU_ARCH_NVIDIA_TURING_PLUS: return "NVIDIA GeForce/RTX (Turing or newer)";
        case IB_GPU_ARCH_NVIDIA_LEGACY_OLD:  return "NVIDIA Legacy GPU (Kepler or older)";
        case IB_GPU_ARCH_AMD_RADEON:         return "AMD Radeon Graphics";
        case IB_GPU_ARCH_INTEL_GRAPHICS:     return "Intel Graphics";
        case IB_GPU_ARCH_VIRTUAL:            return "Virtual Display Adapter";
        default:                             return "Unknown PCI Display Adapter";
    }
}

uint32_t ib_pci_default_vram_mb(uint16_t vendor_id, uint16_t device_id) {
    size_t count = sizeof(k_known_gpus) / sizeof(k_known_gpus[0]);
    for (size_t i = 0; i < count; ++i) {
        if (k_known_gpus[i].vendor_id == vendor_id &&
            k_known_gpus[i].device_id == device_id) {
            return k_known_gpus[i].default_vram_mb;
        }
    }
    return 0;
}
