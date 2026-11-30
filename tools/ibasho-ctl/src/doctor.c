#include "ibasho_ctl.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/statvfs.h>

static void print_check(const char *tag, const char *col, bool color, const char *msg) {
    if (color) {
        printf("  %s[%s]%s %s\n", col, tag, COL_RST, msg);
    } else {
        printf("  [%s] %s\n", tag, msg);
    }
}

int cmd_doctor(bool color) {
    ib_print_banner("System Health Doctor", color);

    int ok_cnt = 0, warn_cnt = 0, fail_cnt = 0;
    char buf[1024];

    /* 1. Hardware env + Maxwell/Pascal nvidia-open safety check */
    ib_hw_env_t hw;
    if (ib_load_hw_env("/etc/ibasho/hardware.env", &hw) == 0) {
        if (hw.block_nvidia_open) {
            char *p1[] = { "pacman", "-Q", "nvidia-open", NULL };
            char *p2[] = { "pacman", "-Q", "nvidia-open-dkms", NULL };
            int r1 = ib_capture_cmd(p1, buf, sizeof(buf));
            int r2 = ib_capture_cmd(p2, buf, sizeof(buf));
            if (r1 == 0 || r2 == 0) {
                print_check("FAIL", COL_TERRA, color,
                            "DANGER: nvidia-open is installed on Maxwell/Pascal GPU! Remove it immediately.");
                fail_cnt++;
            } else {
                char msg[192];
                snprintf(msg, sizeof(msg),
                         "GPU safety guard intact (%s -> %s, nvidia-open blocked)",
                         hw.gpu_arch, hw.gpu_stack);
                print_check(" OK ", COL_SAGE, color, msg);
                ok_cnt++;
            }
        } else {
            char msg[192];
            snprintf(msg, sizeof(msg), "GPU profile verified (%s -> %s)",
                     hw.vm_type, hw.gpu_stack);
            print_check(" OK ", COL_SAGE, color, msg);
            ok_cnt++;
        }
    } else {
        print_check("WARN", COL_GOLD, color,
                    "/etc/ibasho/hardware.env missing — run 'sudo ibasho-hw --emit-env > /etc/ibasho/hardware.env'");
        warn_cnt++;
    }

    /* 2. Failed systemd units */
    char *fail_argv[] = { "systemctl", "--failed", "--no-legend", "--plain", NULL };
    ib_capture_cmd(fail_argv, buf, sizeof(buf));
    int failed_units = 0;
    for (char *p = buf; *p; ++p) {
        if (*p == '\n') failed_units++;
    }
    if (failed_units == 0) {
        print_check(" OK ", COL_SAGE, color, "Systemd health: 0 failed units");
        ok_cnt++;
    } else {
        char msg[128];
        snprintf(msg, sizeof(msg), "Systemd reports %d failed unit(s) (check 'systemctl --failed')", failed_units);
        print_check("FAIL", COL_TERRA, color, msg);
        fail_cnt++;
    }

    /* 3. ZRAM swap protection */
    FILE *sw = fopen("/proc/swaps", "r");
    bool zram_found = false;
    if (sw) {
        while (fgets(buf, sizeof(buf), sw)) {
            if (strstr(buf, "zram")) {
                zram_found = true;
                break;
            }
        }
        fclose(sw);
    }
    if (zram_found) {
        print_check(" OK ", COL_SAGE, color, "ZRAM compressed swap active");
        ok_cnt++;
    } else if (hw.zram_enabled) {
        print_check("WARN", COL_GOLD, color, "ZRAM configured but not active in /proc/swaps");
        warn_cnt++;
    } else {
        print_check(" OK ", COL_SAGE, color, "ZRAM not required for current RAM size");
        ok_cnt++;
    }

    /* 4. UFW Firewall */
    char *ufw_argv[] = { "systemctl", "is-active", "ufw.service", NULL };
    if (ib_capture_cmd(ufw_argv, buf, sizeof(buf)) == 0) {
        print_check(" OK ", COL_SAGE, color, "Firewall (ufw.service) active");
        ok_cnt++;
    } else {
        print_check("WARN", COL_GOLD, color, "Firewall (ufw.service) is NOT active");
        warn_cnt++;
    }

    /* 5. PipeWire audio stack */
    if (ib_cmd_exists("wpctl") && ib_cmd_exists("pipewire")) {
        print_check(" OK ", COL_SAGE, color, "PipeWire + WirePlumber audio stack installed");
        ok_cnt++;
    } else {
        print_check("WARN", COL_GOLD, color, "PipeWire/wpctl missing");
        warn_cnt++;
    }

    /* 6. Timeshift snapshots + cronie */
    char *cron_argv[] = { "systemctl", "is-active", "cronie.service", NULL };
    bool ts_cfg = ib_file_exists("/etc/timeshift/timeshift.json");
    bool cron_ok = (ib_capture_cmd(cron_argv, buf, sizeof(buf)) == 0);
    if (ts_cfg && cron_ok) {
        print_check(" OK ", COL_SAGE, color, "Timeshift snapshot config & cronie scheduler active");
        ok_cnt++;
    } else {
        print_check("WARN", COL_GOLD, color, "Timeshift config or cronie.service incomplete");
        warn_cnt++;
    }

    /* 7. Dolphin-on-Hyprland integration */
    const char *home = getenv("HOME");
    char qt6_path[512] = "";
    if (home) snprintf(qt6_path, sizeof(qt6_path), "%s/.config/qt6ct/qt6ct.conf", home);
    bool xdg_menu = ib_file_exists("/etc/xdg/menus/arch-applications.menu");
    if (xdg_menu && (!home || ib_file_exists(qt6_path))) {
        print_check(" OK ", COL_SAGE, color, "Dolphin XDG menu & Qt6 Komorebi theme configured");
        ok_cnt++;
    } else if (ib_cmd_exists("dolphin")) {
        print_check("WARN", COL_GOLD, color, "Dolphin installed, but XDG menu or qt6ct.conf missing");
        warn_cnt++;
    } else {
        print_check(" OK ", COL_SAGE, color, "Minimal base mode (desktop not installed yet)");
        ok_cnt++;
    }

    /* 8. Root filesystem free space via POSIX statvfs */
    struct statvfs vfs;
    if (statvfs("/", &vfs) == 0) {
        double free_gb = ((double)vfs.f_bavail * (double)vfs.f_frsize) / (1024.0 * 1024.0 * 1024.0);
        double pct_free = (vfs.f_blocks > 0)
            ? (100.0 * (double)vfs.f_bavail / (double)vfs.f_blocks) : 0.0;
        char msg[128];
        snprintf(msg, sizeof(msg), "Root disk space: %.1f GiB free (%.0f%%)", free_gb, pct_free);
        if (free_gb < 3.0 || pct_free < 8.0) {
            print_check("FAIL", COL_TERRA, color, msg);
            fail_cnt++;
        } else if (free_gb < 6.0 || pct_free < 15.0) {
            print_check("WARN", COL_GOLD, color, msg);
            warn_cnt++;
        } else {
            print_check(" OK ", COL_SAGE, color, msg);
            ok_cnt++;
        }
    }

    printf("\n  Summary: %d ok, %d warning(s), %d failure(s)\n\n", ok_cnt, warn_cnt, fail_cnt);
    return (fail_cnt == 0) ? 0 : 1;
}
