#ifndef IBASHO_HW_H
#define IBASHO_HW_H

#include <stdbool.h>
#include <stdint.h>

#define IBASHO_HW_VERSION "0.2.0"
#define IB_MAX_GPUS 8

typedef enum {
    IB_CPU_UNKNOWN = 0,
    IB_CPU_INTEL,
    IB_CPU_AMD
} ib_cpu_vendor_t;

typedef enum {
    IB_VM_NONE = 0,
    IB_VM_VIRTUALBOX,
    IB_VM_VMWARE,
    IB_VM_QEMU,
    IB_VM_HYPERV,
    IB_VM_GENERIC
} ib_vm_type_t;

typedef enum {
    IB_GPU_VENDOR_UNKNOWN = 0,
    IB_GPU_VENDOR_NVIDIA,
    IB_GPU_VENDOR_AMD,
    IB_GPU_VENDOR_INTEL,
    IB_GPU_VENDOR_VIRTUAL
} ib_gpu_vendor_t;

typedef enum {
    IB_GPU_ARCH_UNKNOWN = 0,
    IB_GPU_ARCH_NVIDIA_LEGACY_OLD,   /* Fermi / Kepler (pre-Maxwell) */
    IB_GPU_ARCH_NVIDIA_MAXWELL,      /* GM10x / GM20x (e.g. GTX 960) */
    IB_GPU_ARCH_NVIDIA_PASCAL,       /* GP10x (GTX 10xx) */
    IB_GPU_ARCH_NVIDIA_VOLTA,        /* GV100 */
    IB_GPU_ARCH_NVIDIA_TURING_PLUS,  /* GTX 16xx, RTX 20xx/30xx/40xx/50xx */
    IB_GPU_ARCH_AMD_RADEON,
    IB_GPU_ARCH_INTEL_GRAPHICS,
    IB_GPU_ARCH_VIRTUAL
} ib_gpu_arch_t;

typedef enum {
    IB_NVIDIA_PREF_AUTO = 0,         /* Smart default: legacy-580 for Maxwell/Pascal, open for Turing+ */
    IB_NVIDIA_PREF_OPEN,             /* Strictly open-source (nouveau + NVK on Maxwell/Pascal) */
    IB_NVIDIA_PREF_LEGACY580         /* Explicit nvidia-580xx-dkms + linux-lts for Maxwell/Pascal */
} ib_nvidia_pref_t;

typedef enum {
    IB_STACK_FALLBACK_MESA = 0,
    IB_STACK_VM_MESA,
    IB_STACK_NVIDIA_LEGACY_580,
    IB_STACK_NVIDIA_OPEN_DKMS,
    IB_STACK_NVIDIA_NOUVEAU_NVK,
    IB_STACK_AMD_MESA,
    IB_STACK_INTEL_MESA
} ib_gpu_stack_t;

typedef enum {
    IB_FORM_DESKTOP = 0,
    IB_FORM_LAPTOP
} ib_form_factor_t;

typedef enum {
    IB_HYPR_COZY_FULL = 0,           /* Full soft Japanese blur + animations (> 2 GB VRAM) */
    IB_HYPR_COZY_LITE,               /* VRAM-friendly cozy Japanese style (<= 2 GB VRAM / Nouveau) */
    IB_HYPR_VM                       /* VirtualBox / VMware / QEMU safe Wayland settings */
} ib_hypr_profile_t;

typedef struct {
    char slot[32];
    uint16_t vendor_id;
    uint16_t device_id;
    uint32_t pci_class;
    ib_gpu_vendor_t vendor;
    ib_gpu_arch_t arch;
    char model[96];
    uint32_t vram_mb;
    bool is_boot_vga;
} ib_gpu_info_t;

typedef struct {
    ib_cpu_vendor_t cpu_vendor;
    char cpu_model[128];
    uint32_t cpu_cores;
    uint32_t ram_total_mb;
    ib_vm_type_t vm_type;
    ib_form_factor_t form_factor;
    int dmi_chassis_type;
    bool has_system_battery;
    bool has_backlight;
    char dmi_vendor[96];
    char dmi_product[96];
    int gpu_count;
    ib_gpu_info_t gpus[IB_MAX_GPUS];
    int primary_gpu_idx;
} ib_hw_profile_t;

typedef struct {
    ib_gpu_stack_t gpu_stack;
    ib_hypr_profile_t hypr_profile;
    bool block_nvidia_open;
    bool strip_kms_hook;
    bool enable_zram;
    uint32_t zram_mb;
    uint32_t effective_vram_mb;
    char kernel_pkg[64];
    char kernel_headers_pkg[64];
    char microcode_pkg[32];
    char repo_pkgs[512];
    char aur_pkgs[256];
    char kernel_params[256];
    char initramfs_modules[128];
    char hypr_env[512];
    char notes[512];
} ib_driver_plan_t;

/* pci_db.c */
ib_gpu_vendor_t ib_pci_classify_vendor(uint16_t vendor_id);
ib_gpu_arch_t ib_pci_classify_arch(uint16_t vendor_id, uint16_t device_id);
const char *ib_pci_lookup_name(uint16_t vendor_id, uint16_t device_id);
uint32_t ib_pci_default_vram_mb(uint16_t vendor_id, uint16_t device_id);

/* probe.c */
int ib_probe_hardware(const char *sysroot, ib_hw_profile_t *out);

/* planner.c */
void ib_plan_build(const ib_hw_profile_t *hw,
                   ib_nvidia_pref_t nvidia_pref,
                   uint32_t vram_override_mb,
                   ib_driver_plan_t *out);

/* String helpers */
const char *ib_cpu_vendor_str(ib_cpu_vendor_t v);
const char *ib_vm_type_str(ib_vm_type_t v);
const char *ib_form_factor_str(ib_form_factor_t f);
const char *ib_gpu_vendor_str(ib_gpu_vendor_t v);
const char *ib_gpu_arch_str(ib_gpu_arch_t a);
const char *ib_gpu_stack_str(ib_gpu_stack_t s);
const char *ib_hypr_profile_str(ib_hypr_profile_t p);

#endif /* IBASHO_HW_H */
