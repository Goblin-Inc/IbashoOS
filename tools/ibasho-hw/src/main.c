#include "ibasho_hw.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef enum {
    OUT_SCAN = 0,
    OUT_ENV,
    OUT_JSON
} out_mode_t;

static void print_usage(const char *prog) {
    printf(
        "ibasho-hw %s — IbashoOS Smart Hardware Detector & Driver Planner\n"
        "\n"
        "Usage: %s [OPTIONS]\n"
        "\n"
        "Options:\n"
        "  --scan                    Human-readable hardware & driver report (default)\n"
        "  --emit-env                Emit shell-sourceable IBASHO_* variables\n"
        "  --emit-json               Emit structured JSON report\n"
        "  --nvidia-mode <mode>      NVIDIA strategy for Maxwell/Pascal:\n"
        "                              auto   (default: legacy-580 for Maxwell/Pascal, open for Turing+)\n"
        "                              legacy (nvidia-580xx-dkms + linux-lts, full clocks/gaming)\n"
        "                              open   (pure open-source nouveau + NVK)\n"
        "  --sysroot <dir>           Read /proc and /sys from <dir> (for mock testing)\n"
        "  --vram-mb <N>             Override detected primary GPU VRAM in MiB\n"
        "  --no-color                Disable ANSI colors in --scan output\n"
        "  --version                 Show version\n"
        "  -h, --help                Show this help\n",
        IBASHO_HW_VERSION, prog);
}

static void json_print_escaped(const char *s) {
    putchar('"');
    for (; s && *s; ++s) {
        if (*s == '"' || *s == '\\') {
            putchar('\\');
            putchar(*s);
        } else if (*s == '\n') {
            fputs("\\n", stdout);
        } else {
            putchar(*s);
        }
    }
    putchar('"');
}

static void print_scan(const ib_hw_profile_t *hw, const ib_driver_plan_t *plan, bool color) {
    const char *c_title = color ? "\033[38;5;216m" : "";  /* Warm sakura/peach */
    const char *c_key   = color ? "\033[38;5;180m" : "";  /* Warm gold */
    const char *c_ok    = color ? "\033[38;5;108m" : "";  /* Soft moss green */
    const char *c_warn  = color ? "\033[38;5;210m" : "";  /* Soft autumn red */
    const char *c_dim   = color ? "\033[38;5;245m" : "";
    const char *c_rst   = color ? "\033[0m" : "";

    printf("\n%s  居場所  IbashoOS Hardware Probe v%s%s\n", c_title, IBASHO_HW_VERSION, c_rst);
    printf("%s  ──────────────────────────────────────────────────────%s\n", c_dim, c_rst);

    printf("  %sEnvironment :%s %s", c_key, c_rst, ib_vm_type_str(hw->vm_type));
    if (hw->dmi_product[0] != '\0') {
        printf(" %s(%s / %s)%s", c_dim, hw->dmi_vendor, hw->dmi_product, c_rst);
    }
    printf("\n");

    printf("  %sForm Factor :%s %s %s(battery=%s, backlight=%s, chassis=%d)%s\n",
           c_key, c_rst, ib_form_factor_str(hw->form_factor), c_dim,
           hw->has_system_battery ? "yes" : "no",
           hw->has_backlight ? "yes" : "no",
           hw->dmi_chassis_type, c_rst);

    printf("  %sCPU         :%s %s (%u threads, vendor=%s)\n",
           c_key, c_rst, hw->cpu_model, hw->cpu_cores, ib_cpu_vendor_str(hw->cpu_vendor));
    printf("  %sRAM         :%s %u MiB%s\n",
           c_key, c_rst, hw->ram_total_mb,
           plan->enable_zram ? " (zram enabled)" : "");

    printf("  %sGPUs found  :%s %d\n", c_key, c_rst, hw->gpu_count);
    for (int i = 0; i < hw->gpu_count; ++i) {
        const ib_gpu_info_t *g = &hw->gpus[i];
        printf("    [%d] %s [%04x:%04x] %s (%s)%s\n",
               i, g->slot, g->vendor_id, g->device_id,
               g->model, ib_gpu_arch_str(g->arch),
               (i == hw->primary_gpu_idx) ? "  <-- primary" : "");
    }

    printf("\n%s  Recommended IbashoOS Driver & System Plan%s\n", c_title, c_rst);
    printf("%s  ──────────────────────────────────────────────────────%s\n", c_dim, c_rst);

    printf("  %sGPU Stack   :%s %s%s%s\n", c_key, c_rst, c_ok, ib_gpu_stack_str(plan->gpu_stack), c_rst);
    if (plan->block_nvidia_open) {
        printf("  %sSafety Guard:%s %snvidia-open / mainline nvidia BLOCKED (Maxwell/Pascal protection)%s\n",
               c_key, c_rst, c_warn, c_rst);
    }
    printf("  %sKernel      :%s %s%s%s\n", c_key, c_rst, plan->kernel_pkg,
           plan->kernel_headers_pkg[0] ? " + " : "", plan->kernel_headers_pkg);
    printf("  %sMicrocode   :%s %s\n", c_key, c_rst,
           plan->microcode_pkg[0] ? plan->microcode_pkg : "(none / VM)");
    printf("  %sHyprland    :%s %s (effective VRAM: %u MiB)\n",
           c_key, c_rst, ib_hypr_profile_str(plan->hypr_profile), plan->effective_vram_mb);
    if (plan->enable_zram) {
        printf("  %sZRAM        :%s %u MiB (zstd)\n", c_key, c_rst, plan->zram_mb);
    }
    printf("  %sRepo pkgs   :%s %s\n", c_key, c_rst, plan->repo_pkgs);
    if (plan->aur_pkgs[0] != '\0') {
        printf("  %sAUR pkgs    :%s %s\n", c_key, c_rst, plan->aur_pkgs);
    }
    if (plan->kernel_params[0] != '\0') {
        printf("  %sKernel args :%s %s\n", c_key, c_rst, plan->kernel_params);
    }
    if (plan->initramfs_modules[0] != '\0') {
        printf("  %sInitramfs   :%s MODULES=(%s)%s\n", c_key, c_rst,
               plan->initramfs_modules,
               plan->strip_kms_hook ? " [strip kms hook]" : "");
    }
    if (plan->hypr_env[0] != '\0') {
        printf("  %sHyprland env:%s %s\n", c_key, c_rst, plan->hypr_env);
    }
    printf("\n  %sNote:%s %s\n\n", c_dim, c_rst, plan->notes);
}

static void print_env(const ib_hw_profile_t *hw, const ib_driver_plan_t *plan) {
    const ib_gpu_info_t *g = (hw->primary_gpu_idx >= 0) ? &hw->gpus[hw->primary_gpu_idx] : NULL;
    printf("# Generated by ibasho-hw v%s\n", IBASHO_HW_VERSION);
    printf("IBASHO_VM_TYPE=\"%s\"\n", ib_vm_type_str(hw->vm_type));
    printf("IBASHO_FORM_FACTOR=\"%s\"\n", ib_form_factor_str(hw->form_factor));
    printf("IBASHO_HAS_BATTERY=\"%s\"\n", hw->has_system_battery ? "1" : "0");
    printf("IBASHO_HAS_BACKLIGHT=\"%s\"\n", hw->has_backlight ? "1" : "0");
    printf("IBASHO_CPU_VENDOR=\"%s\"\n", ib_cpu_vendor_str(hw->cpu_vendor));
    printf("IBASHO_CPU_CORES=\"%u\"\n", hw->cpu_cores);
    printf("IBASHO_RAM_MB=\"%u\"\n", hw->ram_total_mb);
    printf("IBASHO_GPU_VENDOR=\"%s\"\n", g ? ib_gpu_vendor_str(g->vendor) : "unknown");
    printf("IBASHO_GPU_ARCH=\"%s\"\n", g ? ib_gpu_arch_str(g->arch) : "unknown");
    printf("IBASHO_GPU_PCI_ID=\"%04x:%04x\"\n", g ? g->vendor_id : 0, g ? g->device_id : 0);
    printf("IBASHO_GPU_VRAM_MB=\"%u\"\n", plan->effective_vram_mb);
    printf("IBASHO_GPU_STACK=\"%s\"\n", ib_gpu_stack_str(plan->gpu_stack));
    printf("IBASHO_BLOCK_NVIDIA_OPEN=\"%s\"\n", plan->block_nvidia_open ? "1" : "0");
    printf("IBASHO_STRIP_KMS_HOOK=\"%s\"\n", plan->strip_kms_hook ? "1" : "0");
    printf("IBASHO_KERNEL_PKG=\"%s\"\n", plan->kernel_pkg);
    printf("IBASHO_KERNEL_HEADERS_PKG=\"%s\"\n", plan->kernel_headers_pkg);
    printf("IBASHO_MICROCODE_PKG=\"%s\"\n", plan->microcode_pkg);
    printf("IBASHO_GPU_REPO_PKGS=\"%s\"\n", plan->repo_pkgs);
    printf("IBASHO_GPU_AUR_PKGS=\"%s\"\n", plan->aur_pkgs);
    printf("IBASHO_KERNEL_PARAMS=\"%s\"\n", plan->kernel_params);
    printf("IBASHO_INITRAMFS_MODULES=\"%s\"\n", plan->initramfs_modules);
    printf("IBASHO_HYPR_PROFILE=\"%s\"\n", ib_hypr_profile_str(plan->hypr_profile));
    printf("IBASHO_HYPR_ENV=\"%s\"\n", plan->hypr_env);
    printf("IBASHO_ZRAM_ENABLE=\"%s\"\n", plan->enable_zram ? "1" : "0");
    printf("IBASHO_ZRAM_MB=\"%u\"\n", plan->zram_mb);
}

static void print_json(const ib_hw_profile_t *hw, const ib_driver_plan_t *plan) {
    const ib_gpu_info_t *g = (hw->primary_gpu_idx >= 0) ? &hw->gpus[hw->primary_gpu_idx] : NULL;
    printf("{\n");
    printf("  \"version\": "); json_print_escaped(IBASHO_HW_VERSION); printf(",\n");
    printf("  \"environment\": "); json_print_escaped(ib_vm_type_str(hw->vm_type)); printf(",\n");
    printf("  \"form_factor\": "); json_print_escaped(ib_form_factor_str(hw->form_factor)); printf(",\n");
    printf("  \"has_battery\": %s,\n", hw->has_system_battery ? "true" : "false");
    printf("  \"has_backlight\": %s,\n", hw->has_backlight ? "true" : "false");
    printf("  \"dmi_chassis_type\": %d,\n", hw->dmi_chassis_type);
    printf("  \"cpu\": {\"vendor\": "); json_print_escaped(ib_cpu_vendor_str(hw->cpu_vendor));
    printf(", \"model\": "); json_print_escaped(hw->cpu_model);
    printf(", \"cores\": %u},\n", hw->cpu_cores);
    printf("  \"ram_mb\": %u,\n", hw->ram_total_mb);
    printf("  \"primary_gpu\": {\n");
    printf("    \"model\": "); json_print_escaped(g ? g->model : "none"); printf(",\n");
    printf("    \"vendor\": "); json_print_escaped(g ? ib_gpu_vendor_str(g->vendor) : "unknown"); printf(",\n");
    printf("    \"arch\": "); json_print_escaped(g ? ib_gpu_arch_str(g->arch) : "unknown"); printf(",\n");
    printf("    \"pci_id\": \"%04x:%04x\",\n", g ? g->vendor_id : 0, g ? g->device_id : 0);
    printf("    \"vram_mb\": %u\n", plan->effective_vram_mb);
    printf("  },\n");
    printf("  \"plan\": {\n");
    printf("    \"gpu_stack\": "); json_print_escaped(ib_gpu_stack_str(plan->gpu_stack)); printf(",\n");
    printf("    \"hypr_profile\": "); json_print_escaped(ib_hypr_profile_str(plan->hypr_profile)); printf(",\n");
    printf("    \"block_nvidia_open\": %s,\n", plan->block_nvidia_open ? "true" : "false");
    printf("    \"strip_kms_hook\": %s,\n", plan->strip_kms_hook ? "true" : "false");
    printf("    \"kernel_pkg\": "); json_print_escaped(plan->kernel_pkg); printf(",\n");
    printf("    \"kernel_headers_pkg\": "); json_print_escaped(plan->kernel_headers_pkg); printf(",\n");
    printf("    \"microcode_pkg\": "); json_print_escaped(plan->microcode_pkg); printf(",\n");
    printf("    \"repo_pkgs\": "); json_print_escaped(plan->repo_pkgs); printf(",\n");
    printf("    \"aur_pkgs\": "); json_print_escaped(plan->aur_pkgs); printf(",\n");
    printf("    \"kernel_params\": "); json_print_escaped(plan->kernel_params); printf(",\n");
    printf("    \"initramfs_modules\": "); json_print_escaped(plan->initramfs_modules); printf(",\n");
    printf("    \"hypr_env\": "); json_print_escaped(plan->hypr_env); printf(",\n");
    printf("    \"enable_zram\": %s,\n", plan->enable_zram ? "true" : "false");
    printf("    \"zram_mb\": %u,\n", plan->zram_mb);
    printf("    \"notes\": "); json_print_escaped(plan->notes); printf("\n");
    printf("  }\n");
    printf("}\n");
}

int main(int argc, char **argv) {
    out_mode_t mode = OUT_SCAN;
    ib_nvidia_pref_t nvidia_pref = IB_NVIDIA_PREF_AUTO;
    const char *sysroot = "";
    uint32_t vram_override = 0;
    bool use_color = true;

    for (int i = 1; i < argc; ++i) {
        if (strcmp(argv[i], "--scan") == 0) {
            mode = OUT_SCAN;
        } else if (strcmp(argv[i], "--emit-env") == 0) {
            mode = OUT_ENV;
        } else if (strcmp(argv[i], "--emit-json") == 0) {
            mode = OUT_JSON;
        } else if (strcmp(argv[i], "--no-color") == 0) {
            use_color = false;
        } else if (strcmp(argv[i], "--version") == 0) {
            printf("ibasho-hw %s\n", IBASHO_HW_VERSION);
            return 0;
        } else if (strcmp(argv[i], "-h") == 0 || strcmp(argv[i], "--help") == 0) {
            print_usage(argv[0]);
            return 0;
        } else if (strcmp(argv[i], "--sysroot") == 0 && i + 1 < argc) {
            sysroot = argv[++i];
        } else if (strcmp(argv[i], "--vram-mb") == 0 && i + 1 < argc) {
            vram_override = (uint32_t)strtoul(argv[++i], NULL, 10);
        } else if (strcmp(argv[i], "--nvidia-mode") == 0 && i + 1 < argc) {
            const char *m = argv[++i];
            if (strcmp(m, "auto") == 0) nvidia_pref = IB_NVIDIA_PREF_AUTO;
            else if (strcmp(m, "open") == 0) nvidia_pref = IB_NVIDIA_PREF_OPEN;
            else if (strcmp(m, "legacy") == 0) nvidia_pref = IB_NVIDIA_PREF_LEGACY580;
            else {
                fprintf(stderr, "Error: unknown --nvidia-mode '%s' (expected auto|legacy|open)\n", m);
                return 2;
            }
        } else {
            fprintf(stderr, "Error: unknown argument '%s'\n", argv[i]);
            print_usage(argv[0]);
            return 2;
        }
    }

    ib_hw_profile_t hw;
    if (ib_probe_hardware(sysroot, &hw) != 0) {
        fprintf(stderr, "Error: failed to probe hardware.\n");
        return 1;
    }

    ib_driver_plan_t plan;
    ib_plan_build(&hw, nvidia_pref, vram_override, &plan);

    switch (mode) {
        case OUT_ENV:  print_env(&hw, &plan); break;
        case OUT_JSON: print_json(&hw, &plan); break;
        default:       print_scan(&hw, &plan, use_color); break;
    }

    return 0;
}
