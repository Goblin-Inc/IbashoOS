#include "ibasho_ctl.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/statvfs.h>
#include <sys/utsname.h>

static void format_uptime(char *buf, size_t sz) {
    FILE *f = fopen("/proc/uptime", "r");
    if (!f) {
        snprintf(buf, sz, "unknown");
        return;
    }
    double secs = 0.0;
    if (fscanf(f, "%lf", &secs) != 1) secs = 0.0;
    fclose(f);

    unsigned long total = (unsigned long)secs;
    unsigned long days  = total / 86400UL;
    unsigned long hours = (total % 86400UL) / 3600UL;
    unsigned long mins  = (total % 3600UL) / 60UL;

    if (days > 0) snprintf(buf, sz, "%lud %luh %lum", days, hours, mins);
    else if (hours > 0) snprintf(buf, sz, "%luh %lum", hours, mins);
    else snprintf(buf, sz, "%lum", mins);
}

static void read_mem_summary(unsigned long *used_mb, unsigned long *total_mb) {
    *used_mb = 0;
    *total_mb = 0;
    FILE *f = fopen("/proc/meminfo", "r");
    if (!f) return;

    unsigned long mem_total = 0, mem_avail = 0;
    char line[256];
    while (fgets(line, sizeof(line), f)) {
        if (strncmp(line, "MemTotal:", 9) == 0) {
            sscanf(line + 9, "%lu", &mem_total);
        } else if (strncmp(line, "MemAvailable:", 13) == 0) {
            sscanf(line + 13, "%lu", &mem_avail);
        }
    }
    fclose(f);

    *total_mb = mem_total / 1024UL;
    if (mem_total >= mem_avail) {
        *used_mb = (mem_total - mem_avail) / 1024UL;
    }
}

static bool read_zram_active(unsigned long *zram_mb) {
    *zram_mb = 0;
    FILE *f = fopen("/proc/swaps", "r");
    if (!f) return false;

    char line[256];
    bool active = false;
    while (fgets(line, sizeof(line), f)) {
        if (strstr(line, "zram")) {
            char dev[64], type[32];
            unsigned long size_kb = 0;
            if (sscanf(line, "%63s %31s %lu", dev, type, &size_kb) == 3) {
                *zram_mb = size_kb / 1024UL;
                active = true;
                break;
            }
        }
    }
    fclose(f);
    return active;
}

int cmd_status(bool color) {
    const char *ck = color ? COL_SAGE : "";
    const char *ct = color ? COL_TEXT : "";
    const char *cm = color ? COL_MUTED : "";
    const char *cg = color ? COL_GOLD : "";
    const char *cr = color ? COL_RST : "";

    ib_print_banner("System Status", color);

    char os_name[128] = "IbashoOS";
    ib_read_kv_file("/etc/os-release", "PRETTY_NAME", os_name, sizeof(os_name));

    struct utsname uts;
    memset(&uts, 0, sizeof(uts));
    uname(&uts);

    char uptime_str[64];
    format_uptime(uptime_str, sizeof(uptime_str));

    unsigned long mem_used = 0, mem_total = 0;
    read_mem_summary(&mem_used, &mem_total);

    unsigned long zram_mb = 0;
    bool zram_on = read_zram_active(&zram_mb);

    ib_hw_env_t hw;
    bool has_hw = (ib_load_hw_env("/etc/ibasho/hardware.env", &hw) == 0);

    struct statvfs vfs;
    double disk_used_gb = 0.0, disk_total_gb = 0.0;
    if (statvfs("/", &vfs) == 0) {
        double bsize = (double)vfs.f_frsize;
        disk_total_gb = ((double)vfs.f_blocks * bsize) / (1024.0 * 1024.0 * 1024.0);
        disk_used_gb  = ((double)(vfs.f_blocks - vfs.f_bfree) * bsize) / (1024.0 * 1024.0 * 1024.0);
    }

    char out[256];
    char *ufw_argv[] = { "systemctl", "is-active", "ufw.service", NULL };
    int ufw_rc = ib_capture_cmd(ufw_argv, out, sizeof(out));
    const char *ufw_state = (ufw_rc == 0) ? "active" : "inactive";

    char failed_buf[512];
    char *fail_argv[] = { "systemctl", "--failed", "--no-legend", "--plain", NULL };
    ib_capture_cmd(fail_argv, failed_buf, sizeof(failed_buf));
    int failed_cnt = 0;
    for (char *p = failed_buf; *p; ++p) {
        if (*p == '\n') failed_cnt++;
    }

    printf("  %sOS          :%s %s%s%s\n", ck, cr, cg, os_name, cr);
    printf("  %sKernel      :%s %s%s (%s)%s\n", ck, cr, ct, uts.release, uts.machine, cr);
    printf("  %sUptime      :%s %s\n", ck, cr, uptime_str);
    printf("  %sMemory      :%s %lu / %lu MiB", ck, cr, mem_used, mem_total);
    if (zram_on) {
        printf("  %s(ZRAM: %lu MiB zstd)%s\n", cm, zram_mb, cr);
    } else {
        printf("  %s(ZRAM: off)%s\n", cm, cr);
    }
    printf("  %sRoot Disk   :%s %.1f / %.1f GiB\n", ck, cr, disk_used_gb, disk_total_gb);

    if (has_hw) {
        printf("  %sEnvironment :%s %s %s(%s)%s\n", ck, cr, hw.vm_type, cm, hw.form_factor, cr);
        printf("  %sGPU Stack   :%s %s %s[%s · %s]%s\n",
               ck, cr, hw.gpu_stack, cm, hw.gpu_arch, hw.gpu_pci_id, cr);
        printf("  %sHyprland    :%s %s %s(Maxwell/Pascal guard: %s)%s\n",
               ck, cr, hw.hypr_profile, cm,
               hw.block_nvidia_open ? "ON" : "n/a", cr);
    } else {
        printf("  %sHardware    :%s %s/etc/ibasho/hardware.env not found (run ibasho-hw)%s\n",
               ck, cr, cm, cr);
    }

    printf("  %sFirewall    :%s ufw (%s)\n", ck, cr, ufw_state);
    printf("  %sServices    :%s %d failed systemd unit(s)\n\n", ck, cr, failed_cnt);
    return 0;
}
