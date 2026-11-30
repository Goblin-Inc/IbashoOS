#include "ibasho_ctl.h"

#include <stdio.h>
#include <string.h>
#include <unistd.h>

static void print_usage(bool color) {
    ib_print_banner("System Control CLI v" IBASHO_CTL_VERSION, color);
    printf(
        "  Usage: ibasho-ctl [--no-color] <command> [args...]\n\n"
        "  Commands:\n"
        "    status                     Show OS, kernel, memory/ZRAM, GPU stack & services\n"
        "    doctor                     Run 8-point system health & Maxwell/Pascal safety audit\n"
        "    update [--no-snap|--dry-run]  Snapshot with Timeshift, then upgrade Arch & AUR\n"
        "    profile [show|cozy-full|cozy-lite|vm-safe]  Switch Hyprland performance profile\n"
        "    snap [list|create|restore] Manage & restore Timeshift rollback snapshots\n"
        "    reload [--dry-run]         Reload Hyprland config & restart QuickShell panel\n"
        "    hw [args...]               Run ibasho-hw hardware probe (default: --scan)\n"
        "    wall                       Cycle Japanese wallpaper\n"
        "    version                    Print version\n"
        "    help                       Show this help\n\n");
}

int main(int argc, char **argv) {
    bool color = (isatty(STDOUT_FILENO) == 1);
    int idx = 1;

    while (idx < argc) {
        if (strcmp(argv[idx], "--no-color") == 0) {
            color = false;
            idx++;
        } else if (strcmp(argv[idx], "--color") == 0) {
            color = true;
            idx++;
        } else {
            break;
        }
    }

    if (idx >= argc) {
        return cmd_status(color);
    }

    const char *cmd = argv[idx];
    int sub_argc = argc - (idx + 1);
    char **sub_argv = &argv[idx + 1];

    if (strcmp(cmd, "status") == 0) {
        return cmd_status(color);
    }
    if (strcmp(cmd, "doctor") == 0) {
        return cmd_doctor(color);
    }
    if (strcmp(cmd, "update") == 0) {
        return cmd_update(sub_argc, sub_argv, color);
    }
    if (strcmp(cmd, "profile") == 0) {
        return cmd_profile(sub_argc, sub_argv, color);
    }
    if (strcmp(cmd, "snap") == 0) {
        return cmd_snap(sub_argc, sub_argv, color);
    }
    if (strcmp(cmd, "reload") == 0) {
        return cmd_reload(sub_argc, sub_argv, color);
    }
    if (strcmp(cmd, "hw") == 0) {
        if (sub_argc == 0) {
            char *hw_argv[] = { "ibasho-hw", "--scan", NULL };
            return ib_run_cmd(hw_argv);
        }
        char *hw_argv[32];
        hw_argv[0] = "ibasho-hw";
        int n = (sub_argc > 30) ? 30 : sub_argc;
        for (int i = 0; i < n; ++i) hw_argv[i + 1] = sub_argv[i];
        hw_argv[n + 1] = NULL;
        return ib_run_cmd(hw_argv);
    }
    if (strcmp(cmd, "wall") == 0) {
        char *w_argv[] = { "ibasho-wallpaper", NULL };
        return ib_run_cmd(w_argv);
    }
    if (strcmp(cmd, "version") == 0 || strcmp(cmd, "--version") == 0) {
        printf("ibasho-ctl %s\n", IBASHO_CTL_VERSION);
        return 0;
    }
    if (strcmp(cmd, "help") == 0 || strcmp(cmd, "-h") == 0 || strcmp(cmd, "--help") == 0) {
        print_usage(color);
        return 0;
    }

    fprintf(stderr, "Error: unknown command '%s'\n", cmd);
    print_usage(color);
    return 2;
}
