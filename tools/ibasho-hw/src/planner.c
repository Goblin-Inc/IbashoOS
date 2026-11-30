#include "ibasho_hw.h"

#include <stdio.h>
#include <string.h>

const char *ib_cpu_vendor_str(ib_cpu_vendor_t v) {
    switch (v) {
        case IB_CPU_INTEL: return "intel";
        case IB_CPU_AMD:   return "amd";
        default:           return "unknown";
    }
}

const char *ib_vm_type_str(ib_vm_type_t v) {
    switch (v) {
        case IB_VM_NONE:       return "bare-metal";
        case IB_VM_VIRTUALBOX: return "virtualbox";
        case IB_VM_VMWARE:     return "vmware";
        case IB_VM_QEMU:       return "qemu-kvm";
        case IB_VM_HYPERV:     return "hyper-v";
        case IB_VM_GENERIC:    return "vm-generic";
        default:               return "unknown";
    }
}

const char *ib_form_factor_str(ib_form_factor_t f) {
    switch (f) {
        case IB_FORM_LAPTOP: return "laptop";
        default:             return "desktop";
    }
}

const char *ib_gpu_vendor_str(ib_gpu_vendor_t v) {
    switch (v) {
        case IB_GPU_VENDOR_NVIDIA:  return "nvidia";
        case IB_GPU_VENDOR_AMD:     return "amd";
        case IB_GPU_VENDOR_INTEL:   return "intel";
        case IB_GPU_VENDOR_VIRTUAL: return "virtual";
        default:                    return "unknown";
    }
}

const char *ib_gpu_arch_str(ib_gpu_arch_t a) {
    switch (a) {
        case IB_GPU_ARCH_NVIDIA_LEGACY_OLD:  return "nvidia-kepler-or-older";
        case IB_GPU_ARCH_NVIDIA_MAXWELL:     return "nvidia-maxwell";
        case IB_GPU_ARCH_NVIDIA_PASCAL:      return "nvidia-pascal";
        case IB_GPU_ARCH_NVIDIA_VOLTA:       return "nvidia-volta";
        case IB_GPU_ARCH_NVIDIA_TURING_PLUS: return "nvidia-turing-plus";
        case IB_GPU_ARCH_AMD_RADEON:         return "amd-radeon";
        case IB_GPU_ARCH_INTEL_GRAPHICS:     return "intel-graphics";
        case IB_GPU_ARCH_VIRTUAL:            return "virtual-gpu";
        default:                             return "unknown";
    }
}

const char *ib_gpu_stack_str(ib_gpu_stack_t s) {
    switch (s) {
        case IB_STACK_VM_MESA:           return "vm-mesa";
        case IB_STACK_NVIDIA_LEGACY_580: return "nvidia-legacy-580";
        case IB_STACK_NVIDIA_OPEN_DKMS:  return "nvidia-open-dkms";
        case IB_STACK_NVIDIA_NOUVEAU_NVK:return "nvidia-nouveau-nvk";
        case IB_STACK_AMD_MESA:          return "amd-mesa";
        case IB_STACK_INTEL_MESA:        return "intel-mesa";
        default:                         return "fallback-mesa";
    }
}

const char *ib_hypr_profile_str(ib_hypr_profile_t p) {
    switch (p) {
        case IB_HYPR_COZY_FULL: return "cozy-full";
        case IB_HYPR_COZY_LITE: return "cozy-lite";
        case IB_HYPR_VM:        return "vm-safe";
        default:                return "cozy-lite";
    }
}

static void plan_vm(const ib_hw_profile_t *hw, ib_driver_plan_t *out) {
    out->gpu_stack = IB_STACK_VM_MESA;
    out->hypr_profile = IB_HYPR_VM;
    snprintf(out->kernel_pkg, sizeof(out->kernel_pkg), "linux-lts");
    out->kernel_headers_pkg[0] = '\0';
    out->microcode_pkg[0] = '\0';

    const char *guest_pkg = "";
    switch (hw->vm_type) {
        case IB_VM_VIRTUALBOX: guest_pkg = " virtualbox-guest-utils"; break;
        case IB_VM_VMWARE:     guest_pkg = " open-vm-tools"; break;
        case IB_VM_QEMU:       guest_pkg = " qemu-guest-agent"; break;
        default:               guest_pkg = ""; break;
    }

    snprintf(out->repo_pkgs, sizeof(out->repo_pkgs),
             "mesa lib32-mesa vulkan-swrast lib32-vulkan-swrast%s", guest_pkg);
    snprintf(out->hypr_env, sizeof(out->hypr_env),
             "WLR_NO_HARDWARE_CURSORS=1;WLR_RENDERER_ALLOW_SOFTWARE=1");
    snprintf(out->notes, sizeof(out->notes),
             "Virtual machine detected (%s). Using Mesa + safe VM Wayland settings for Hyprland.",
             ib_vm_type_str(hw->vm_type));
}

static void plan_nvidia(const ib_gpu_info_t *gpu,
                        ib_nvidia_pref_t pref,
                        ib_driver_plan_t *out) {
    snprintf(out->kernel_pkg, sizeof(out->kernel_pkg), "linux-lts");

    if (gpu->arch == IB_GPU_ARCH_NVIDIA_MAXWELL ||
        gpu->arch == IB_GPU_ARCH_NVIDIA_PASCAL ||
        gpu->arch == IB_GPU_ARCH_NVIDIA_VOLTA) {
        /*
         * CRITICAL SAFETY GUARD:
         * Arch's official `nvidia` / `nvidia-open` packages ONLY support Turing+ (RTX 20xx / GTX 16xx).
         * Installing them on Maxwell (e.g. GTX 960) or Pascal breaks graphics completely.
         */
        out->block_nvidia_open = true;

        if (pref == IB_NVIDIA_PREF_OPEN) {
            out->gpu_stack = IB_STACK_NVIDIA_NOUVEAU_NVK;
            out->hypr_profile = IB_HYPR_COZY_LITE;
            snprintf(out->repo_pkgs, sizeof(out->repo_pkgs),
                     "mesa lib32-mesa vulkan-nouveau lib32-vulkan-nouveau");
            snprintf(out->notes, sizeof(out->notes),
                     "NVIDIA %s: nvidia-open BLOCKED. Using open-source Nouveau + NVK (ultra-stable; "
                     "note that Maxwell/Pascal lack open reclocking firmware, so heavy 3D games run at base clocks).",
                     ib_gpu_arch_str(gpu->arch));
        } else {
            out->gpu_stack = IB_STACK_NVIDIA_LEGACY_580;
            out->strip_kms_hook = true;
            snprintf(out->kernel_headers_pkg, sizeof(out->kernel_headers_pkg), "linux-lts-headers");
            snprintf(out->repo_pkgs, sizeof(out->repo_pkgs),
                     "dkms mesa lib32-mesa vulkan-swrast lib32-vulkan-swrast egl-wayland libva-nvidia-driver vulkan-icd-loader lib32-vulkan-icd-loader");
            snprintf(out->aur_pkgs, sizeof(out->aur_pkgs),
                     "nvidia-580xx-dkms nvidia-580xx-utils lib32-nvidia-580xx-utils");
            snprintf(out->kernel_params, sizeof(out->kernel_params),
                     "nvidia_drm.modeset=1 nvidia_drm.fbdev=1");
            snprintf(out->initramfs_modules, sizeof(out->initramfs_modules),
                     "nvidia nvidia_modeset nvidia_uvm nvidia_drm");
            snprintf(out->hypr_env, sizeof(out->hypr_env),
                     "LIBVA_DRIVER_NAME=nvidia;GBM_BACKEND=nvidia-drm;__GLX_VENDOR_LIBRARY_NAME=nvidia");
            snprintf(out->notes, sizeof(out->notes),
                     "NVIDIA %s: nvidia-open BLOCKED. Using frozen legacy branch nvidia-580xx-dkms + linux-lts "
                     "for full GPU clocks, gaming FPS, and hardware video decoding. (Use --nvidia-mode=open for Nouveau/NVK.)",
                     ib_gpu_arch_str(gpu->arch));
        }
        return;
    }

    if (gpu->arch == IB_GPU_ARCH_NVIDIA_TURING_PLUS) {
        if (pref == IB_NVIDIA_PREF_OPEN) {
            out->gpu_stack = IB_STACK_NVIDIA_NOUVEAU_NVK;
            snprintf(out->repo_pkgs, sizeof(out->repo_pkgs),
                     "mesa lib32-mesa vulkan-nouveau lib32-vulkan-nouveau");
            snprintf(out->notes, sizeof(out->notes),
                     "NVIDIA Turing+: using purely open-source Nouveau + NVK as requested.");
        } else {
            out->gpu_stack = IB_STACK_NVIDIA_OPEN_DKMS;
            out->strip_kms_hook = true;
            snprintf(out->kernel_headers_pkg, sizeof(out->kernel_headers_pkg), "linux-lts-headers");
            snprintf(out->repo_pkgs, sizeof(out->repo_pkgs),
                     "dkms nvidia-open-dkms nvidia-utils lib32-nvidia-utils egl-wayland libva-nvidia-driver");
            snprintf(out->kernel_params, sizeof(out->kernel_params),
                     "nvidia_drm.modeset=1 nvidia_drm.fbdev=1");
            snprintf(out->initramfs_modules, sizeof(out->initramfs_modules),
                     "nvidia nvidia_modeset nvidia_uvm nvidia_drm");
            snprintf(out->hypr_env, sizeof(out->hypr_env),
                     "LIBVA_DRIVER_NAME=nvidia;GBM_BACKEND=nvidia-drm;__GLX_VENDOR_LIBRARY_NAME=nvidia");
            snprintf(out->notes, sizeof(out->notes),
                     "NVIDIA Turing+ detected. Using official nvidia-open-dkms + linux-lts.");
        }
        return;
    }

    /* Pre-Maxwell (Kepler / Fermi) */
    out->block_nvidia_open = true;
    out->gpu_stack = IB_STACK_NVIDIA_NOUVEAU_NVK;
    out->hypr_profile = IB_HYPR_COZY_LITE;
    snprintf(out->repo_pkgs, sizeof(out->repo_pkgs), "mesa lib32-mesa");
    snprintf(out->notes, sizeof(out->notes),
             "Legacy pre-Maxwell NVIDIA GPU: nvidia-open and 580xx unsupported; safely falling back to Mesa/Nouveau.");
}

void ib_plan_build(const ib_hw_profile_t *hw,
                   ib_nvidia_pref_t nvidia_pref,
                   uint32_t vram_override_mb,
                   ib_driver_plan_t *out) {
    memset(out, 0, sizeof(*out));
    snprintf(out->kernel_pkg, sizeof(out->kernel_pkg), "linux-lts");

    /* CPU microcode (bare metal only) */
    if (hw->vm_type == IB_VM_NONE) {
        if (hw->cpu_vendor == IB_CPU_INTEL) {
            snprintf(out->microcode_pkg, sizeof(out->microcode_pkg), "intel-ucode");
        } else if (hw->cpu_vendor == IB_CPU_AMD) {
            snprintf(out->microcode_pkg, sizeof(out->microcode_pkg), "amd-ucode");
        }
    }

    /* ZRAM tuning: protect 16GB or smaller systems from hard OOM freezes */
    if (hw->ram_total_mb > 0 && hw->ram_total_mb <= 16896) {
        out->enable_zram = true;
        uint32_t half = hw->ram_total_mb / 2;
        if (half < 2048) half = 2048;
        if (half > 8192) half = 8192;
        out->zram_mb = half;
    }

    /* VM environment overrides GPU stack */
    if (hw->vm_type != IB_VM_NONE) {
        plan_vm(hw, out);
        out->effective_vram_mb = (vram_override_mb > 0) ? vram_override_mb : 128;
        return;
    }

    if (hw->primary_gpu_idx < 0 || hw->primary_gpu_idx >= hw->gpu_count) {
        out->gpu_stack = IB_STACK_FALLBACK_MESA;
        out->hypr_profile = IB_HYPR_COZY_LITE;
        snprintf(out->repo_pkgs, sizeof(out->repo_pkgs), "mesa lib32-mesa");
        snprintf(out->notes, sizeof(out->notes),
                 "No PCI display controller detected; falling back to generic Mesa.");
        return;
    }

    const ib_gpu_info_t *gpu = &hw->gpus[hw->primary_gpu_idx];
    uint32_t vram = (vram_override_mb > 0) ? vram_override_mb : gpu->vram_mb;
    out->effective_vram_mb = vram;

    /* Hyprland VRAM-aware Japanese aesthetic profile */
    if (vram > 0 && vram <= 2048) {
        out->hypr_profile = IB_HYPR_COZY_LITE;
    } else {
        out->hypr_profile = IB_HYPR_COZY_FULL;
    }

    switch (gpu->vendor) {
        case IB_GPU_VENDOR_NVIDIA:
            plan_nvidia(gpu, nvidia_pref, out);
            break;

        case IB_GPU_VENDOR_AMD:
            out->gpu_stack = IB_STACK_AMD_MESA;
            snprintf(out->repo_pkgs, sizeof(out->repo_pkgs),
                     "mesa lib32-mesa vulkan-radeon lib32-vulkan-radeon libva-mesa-driver");
            snprintf(out->notes, sizeof(out->notes),
                     "AMD Radeon detected. Using open-source Mesa + RADV Vulkan + VA-API.");
            break;

        case IB_GPU_VENDOR_INTEL:
            out->gpu_stack = IB_STACK_INTEL_MESA;
            snprintf(out->repo_pkgs, sizeof(out->repo_pkgs),
                     "mesa lib32-mesa vulkan-intel lib32-vulkan-intel intel-media-driver");
            snprintf(out->notes, sizeof(out->notes),
                     "Intel Graphics detected. Using open-source Mesa + ANV Vulkan + Intel VA-API.");
            break;

        default:
            out->gpu_stack = IB_STACK_FALLBACK_MESA;
            out->hypr_profile = IB_HYPR_COZY_LITE;
            snprintf(out->repo_pkgs, sizeof(out->repo_pkgs), "mesa lib32-mesa");
            snprintf(out->notes, sizeof(out->notes),
                     "Unrecognized GPU vendor; falling back safely to Mesa.");
            break;
    }
}
