#include "ibasho_ctl.h"

#include <ctype.h>
#include <errno.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static volatile sig_atomic_t g_prompt_interrupted = 0;

static void on_prompt_signal(int sig) {
    (void)sig;
    g_prompt_interrupted = 1;
}

static bool is_valid_snapshot_name(const char *s) {
    if (!s || s[0] == '\0') return false;
    size_t len = strlen(s);
    if (len > 64) return false;
    /* Must begin with alphanumeric so options like --delete-all can never sneak in */
    if (!isalnum((unsigned char)s[0])) return false;
    if (strstr(s, "..") != NULL) return false;
    for (size_t i = 0; i < len; ++i) {
        unsigned char c = (unsigned char)s[i];
        if (!isalnum(c) && c != '-' && c != '_' && c != '.') {
            return false;
        }
    }
    return true;
}

static int read_prompt_line(const char *prompt, char *buf, size_t buf_size) {
    if (!buf || buf_size == 0) return -1;
    buf[0] = '\0';

    struct sigaction sa, old_int, old_term;
    memset(&sa, 0, sizeof(sa));
    sa.sa_handler = on_prompt_signal;
    sigemptyset(&sa.sa_mask);
    /* Intentionally no SA_RESTART so Ctrl+C interrupts fgets immediately */
    g_prompt_interrupted = 0;
    bool saved_int  = (sigaction(SIGINT,  &sa, &old_int)  == 0);
    bool saved_term = (sigaction(SIGTERM, &sa, &old_term) == 0);

    fputs(prompt, stdout);
    fflush(stdout);

    char *res = fgets(buf, (int)buf_size, stdin);

    if (saved_int)  sigaction(SIGINT,  &old_int,  NULL);
    if (saved_term) sigaction(SIGTERM, &old_term, NULL);

    if (g_prompt_interrupted) {
        fputc('\n', stdout);
        return -2;
    }
    if (!res) {
        return -1;
    }

    size_t len = strlen(buf);
    while (len > 0 && (buf[len - 1] == '\n' || buf[len - 1] == '\r' ||
                       buf[len - 1] == ' '  || buf[len - 1] == '\t')) {
        buf[--len] = '\0';
    }
    char *start = buf;
    while (*start == ' ' || *start == '\t') ++start;
    if (start != buf) memmove(buf, start, strlen(start) + 1);
    return 0;
}

#define MAX_SNAPS 64

static int parse_timeshift_snapshots(const char *list_out, char snaps[][72], int max_snaps) {
    int count = 0;
    const char *p = list_out;

    while (*p && count < max_snaps) {
        const char *eol = strchr(p, '\n');
        size_t llen = eol ? (size_t)(eol - p) : strlen(p);

        char line[256];
        if (llen >= sizeof(line)) llen = sizeof(line) - 1;
        memcpy(line, p, llen);
        line[llen] = '\0';

        /* Timeshift rows look like: "0    >  2026-11-30_21-15-00  O     Comment" */
        char *s = line;
        while (*s && isspace((unsigned char)*s)) ++s;
        if (isdigit((unsigned char)*s)) {
            while (isdigit((unsigned char)*s)) ++s;
            while (*s && isspace((unsigned char)*s)) ++s;
            if (*s == '>') {
                ++s;
                while (*s && isspace((unsigned char)*s)) ++s;
            }
            char tok[72];
            size_t t = 0;
            while (*s && !isspace((unsigned char)*s) && t + 1 < sizeof(tok)) {
                tok[t++] = *s++;
            }
            tok[t] = '\0';

            if (is_valid_snapshot_name(tok) && (strchr(tok, '-') != NULL || strchr(tok, '_') != NULL)) {
                snprintf(snaps[count], 72, "%s", tok);
                count++;
            }
        }

        if (!eol) break;
        p = eol + 1;
    }

    return count;
}

int cmd_update(int argc, char **argv, bool color) {
    bool no_snap = false;
    bool dry_run = false;

    for (int i = 0; i < argc; ++i) {
        if (strcmp(argv[i], "--no-snap") == 0) no_snap = true;
        else if (strcmp(argv[i], "--dry-run") == 0) dry_run = true;
        else {
            fprintf(stderr, "Unknown option for update: '%s'\n", argv[i]);
            return 2;
        }
    }

    ib_print_banner(dry_run ? "Safe System Update (dry-run)" : "Safe System Update", color);

    ib_hw_env_t hw;
    if (ib_load_hw_env("/etc/ibasho/hardware.env", &hw) == 0 && hw.block_nvidia_open) {
        printf("  %s[guard]%s Maxwell/Pascal GPU active (%s): nvidia-open remains blocked.\n",
               color ? COL_GOLD : "", color ? COL_RST : "", hw.gpu_stack);
        if (strcmp(hw.gpu_stack, "nvidia-legacy-580") == 0) {
            printf("  %s[guard]%s Keeping linux-lts + nvidia-580xx-dkms synchronized.\n",
                   color ? COL_MUTED : "", color ? COL_RST : "");
        }
    }

    bool is_root = (geteuid() == 0);

    /* Step 1: Pre-update Timeshift snapshot */
    if (!no_snap && ib_cmd_exists("timeshift")) {
        printf("  1. Creating pre-update Timeshift snapshot...\n");
        if (!dry_run) {
            char *snap_root[] = { "timeshift", "--create", "--comments", "Before ibasho-ctl update", NULL };
            char *snap_sudo[] = { "sudo", "timeshift", "--create", "--comments", "Before ibasho-ctl update", NULL };
            int rc = ib_run_cmd(is_root ? snap_root : snap_sudo);
            if (rc != 0) {
                fprintf(stderr, "  [warn] Timeshift snapshot returned %d (continuing carefully).\n", rc);
            }
        }
    } else {
        printf("  1. Skipping Timeshift snapshot (%s).\n",
               no_snap ? "--no-snap" : "timeshift not installed");
    }

    /* Step 2: Official Arch repos (pacman -Syu) */
    printf("  2. Upgrading official repositories (pacman -Syu)...\n");
    if (!dry_run) {
        char *pac_root[] = { "pacman", "-Syu", NULL };
        char *pac_sudo[] = { "sudo", "pacman", "-Syu", NULL };
        int rc = ib_run_cmd(is_root ? pac_root : pac_sudo);
        if (rc != 0) {
            fprintf(stderr, "  [error] pacman -Syu failed (exit %d).\n", rc);
            return rc;
        }
    }

    /* Step 3: AUR packages via yay (non-root only) */
    if (ib_cmd_exists("yay") && !is_root) {
        printf("  3. Upgrading AUR packages (yay -Sua)...\n");
        if (!dry_run) {
            char *yay_argv[] = { "yay", "-Sua", NULL };
            int rc = ib_run_cmd(yay_argv);
            if (rc != 0) {
                fprintf(stderr, "  [warn] yay -Sua exited with %d.\n", rc);
            }
        }
    } else {
        printf("  3. Skipping AUR update (%s).\n",
               is_root ? "run as normal user for yay" : "yay not installed");
    }

    printf("\n  %s[ok]%s Update %s.\n\n",
           color ? COL_SAGE : "", color ? COL_RST : "",
           dry_run ? "plan verified (no changes made)" : "complete");
    return 0;
}

static int cmd_snap_restore(int argc, char **argv, bool color, bool is_root) {
    const char *req_snap = NULL;
    bool assume_yes = false;
    bool reinstall_grub = false;
    bool dry_run = false;

    for (int i = 0; i < argc; ++i) {
        if (strcmp(argv[i], "--yes") == 0 || strcmp(argv[i], "-y") == 0) {
            assume_yes = true;
        } else if (strcmp(argv[i], "--reinstall-grub") == 0) {
            reinstall_grub = true;
        } else if (strcmp(argv[i], "--dry-run") == 0) {
            dry_run = true;
        } else if (argv[i][0] == '-') {
            fprintf(stderr, "Error: unknown option for 'snap restore': '%s'\n", argv[i]);
            fprintf(stderr, "Usage: ibasho-ctl snap restore [snapshot-name] [--yes] [--reinstall-grub] [--dry-run]\n");
            return 2;
        } else if (req_snap == NULL) {
            req_snap = argv[i];
        } else {
            fprintf(stderr, "Error: unexpected extra argument '%s'\n", argv[i]);
            return 2;
        }
    }

    if (req_snap != NULL && !is_valid_snapshot_name(req_snap)) {
        fprintf(stderr,
                "Error: invalid snapshot name '%s' (allowed: alphanumeric, '-', '_', '.', no '..').\n",
                req_snap);
        return 2;
    }

    ib_print_banner(dry_run ? "Timeshift Restore (dry-run)" : "Timeshift System Restore", color);

    char chosen[72];
    chosen[0] = '\0';

    if (req_snap != NULL) {
        snprintf(chosen, sizeof(chosen), "%s", req_snap);
    } else {
        /* Fetch snapshot list safely via fork/execvp */
        char list_buf[16384];
        char *list_root[] = { "timeshift", "--list", NULL };
        char *list_sudo[] = { "sudo", "timeshift", "--list", NULL };
        int lrc = ib_capture_cmd(is_root ? list_root : list_sudo, list_buf, sizeof(list_buf));
        if (lrc != 0 && list_buf[0] == '\0') {
            fprintf(stderr, "Error: failed to list Timeshift snapshots (exit %d).\n", lrc);
            return 1;
        }

        char snaps[MAX_SNAPS][72];
        int count = parse_timeshift_snapshots(list_buf, snaps, MAX_SNAPS);
        if (count == 0) {
            printf("%s\n", list_buf);
            fprintf(stderr, "No Timeshift snapshots found to restore.\n");
            return 1;
        }

        printf("  Available Timeshift snapshots:\n");
        for (int i = 0; i < count; ++i) {
            printf("    %s[%d]%s %s\n",
                   color ? COL_GOLD : "", i, color ? COL_RST : "", snaps[i]);
        }
        printf("\n");

        if (dry_run) {
            snprintf(chosen, sizeof(chosen), "%s", snaps[0]);
            printf("  %s[dry-run]%s Would prompt to select snapshot (default preview: %s).\n",
                   color ? COL_MUTED : "", color ? COL_RST : "", chosen);
        } else {
            char input[128];
            int prc = read_prompt_line("  Select snapshot number or exact name (empty to cancel): ",
                                       input, sizeof(input));
            if (prc == -2) {
                printf("  Restore cancelled (interrupted).\n");
                return 130;
            }
            if (prc < 0 || input[0] == '\0') {
                printf("  Restore cancelled.\n");
                return 0;
            }

            bool all_digits = true;
            for (size_t i = 0; input[i] != '\0'; ++i) {
                if (!isdigit((unsigned char)input[i])) {
                    all_digits = false;
                    break;
                }
            }

            if (all_digits) {
                errno = 0;
                char *end = NULL;
                long idx = strtol(input, &end, 10);
                if (errno != 0 || end == input || *end != '\0' || idx < 0 || idx >= count) {
                    fprintf(stderr, "Error: selection '%s' is out of range [0..%d].\n", input, count - 1);
                    return 2;
                }
                snprintf(chosen, sizeof(chosen), "%s", snaps[idx]);
            } else {
                if (!is_valid_snapshot_name(input)) {
                    fprintf(stderr, "Error: invalid snapshot name '%s'.\n", input);
                    return 2;
                }
                bool found = false;
                for (int i = 0; i < count; ++i) {
                    if (strcmp(snaps[i], input) == 0) {
                        found = true;
                        break;
                    }
                }
                if (!found) {
                    fprintf(stderr, "Error: snapshot '%s' not found in Timeshift list.\n", input);
                    return 1;
                }
                snprintf(chosen, sizeof(chosen), "%.*s", (int)(sizeof(chosen) - 1), input);
            }
        }
    }

    printf("  Target snapshot : %s%s%s\n", color ? COL_GOLD : "", chosen, color ? COL_RST : "");
    printf("  GRUB handling   : %s\n",
           reinstall_grub ? "reinstall GRUB (--reinstall-grub)"
                          : "preserve existing UEFI/dual-boot GRUB (--skip-grub)");

    char *restore_argv[12];
    int n = 0;
    if (!is_root) restore_argv[n++] = "sudo";
    restore_argv[n++] = "timeshift";
    restore_argv[n++] = "--restore";
    restore_argv[n++] = "--snapshot";
    restore_argv[n++] = chosen;
    if (!reinstall_grub) restore_argv[n++] = "--skip-grub";
    restore_argv[n++] = "--yes";
    restore_argv[n] = NULL;

    if (dry_run) {
        printf("\n  %s[dry-run]%s Would execute:", color ? COL_SAGE : "", color ? COL_RST : "");
        for (int i = 0; i < n; ++i) {
            printf(" %s", restore_argv[i]);
        }
        printf("\n\n");
        return 0;
    }

    if (!assume_yes) {
        printf("\n  %sWARNING:%s This will revert root system files to snapshot '%s'.\n",
               color ? COL_TERRA : "", color ? COL_RST : "", chosen);
        char confirm[64];
        int crc = read_prompt_line("  Type 'YES' to confirm restore (anything else cancels): ",
                                   confirm, sizeof(confirm));
        if (crc == -2) {
            printf("  Restore cancelled (interrupted).\n");
            return 130;
        }
        if (crc < 0 || strcmp(confirm, "YES") != 0) {
            printf("  Restore cancelled; no changes were made.\n\n");
            return 0;
        }
    }

    printf("\n  Restoring snapshot '%s' via Timeshift...\n", chosen);
    int rc = ib_run_cmd(restore_argv);
    if (rc != 0) {
        fprintf(stderr, "  [error] Timeshift restore exited with %d.\n", rc);
        return rc;
    }

    printf("\n  %s[ok]%s Snapshot '%s' restored. Reboot now ('sudo reboot') to complete rollback.\n\n",
           color ? COL_SAGE : "", color ? COL_RST : "", chosen);
    return 0;
}

int cmd_snap(int argc, char **argv, bool color) {
    bool is_root = (geteuid() == 0);
    const char *sub = (argc > 0) ? argv[0] : "list";

    if (strcmp(sub, "restore") == 0) {
        if (!ib_cmd_exists("timeshift")) {
            /* Still validate bad args first when user passes an invalid snapshot name */
            if (argc > 1 && argv[1][0] != '-' && !is_valid_snapshot_name(argv[1])) {
                fprintf(stderr, "Error: invalid snapshot name '%s'.\n", argv[1]);
                return 2;
            }
            fprintf(stderr, "Error: timeshift is not installed.\n");
            return 1;
        }
        return cmd_snap_restore(argc - 1, argv + 1, color, is_root);
    }

    if (!ib_cmd_exists("timeshift")) {
        fprintf(stderr, "Error: timeshift is not installed.\n");
        return 1;
    }

    if (strcmp(sub, "list") == 0) {
        ib_print_banner("Timeshift Snapshots", color);
        char *a_root[] = { "timeshift", "--list", NULL };
        char *a_sudo[] = { "sudo", "timeshift", "--list", NULL };
        return ib_run_cmd(is_root ? a_root : a_sudo);
    }

    if (strcmp(sub, "create") == 0) {
        const char *note = (argc > 1) ? argv[1] : "Manual IbashoOS snapshot";
        ib_print_banner("Creating Timeshift Snapshot", color);
        char *a_root[] = { "timeshift", "--create", "--comments", (char *)note, NULL };
        char *a_sudo[] = { "sudo", "timeshift", "--create", "--comments", (char *)note, NULL };
        return ib_run_cmd(is_root ? a_root : a_sudo);
    }

    fprintf(stderr, "Usage: ibasho-ctl snap [list | create [comment] | restore [name] [--yes] [--reinstall-grub] [--dry-run]]\n");
    return 2;
}

int cmd_reload(int argc, char **argv, bool color) {
    bool dry_run = false;
    for (int i = 0; i < argc; ++i) {
        if (strcmp(argv[i], "--dry-run") == 0) {
            dry_run = true;
        } else {
            fprintf(stderr, "Unknown option for reload: '%s'\n", argv[i]);
            return 2;
        }
    }

    ib_print_banner(dry_run ? "Desktop Reload (dry-run)" : "Reloading Hyprland & QuickShell", color);

    if (dry_run) {
        printf("  1. Would reload Hyprland config: hyprctl reload\n");
        printf("  2. Would restart QuickShell service: systemctl --user restart ibasho-shell.service\n\n");
        return 0;
    }

    int final_rc = 0;

    if (ib_cmd_exists("hyprctl") && getenv("HYPRLAND_INSTANCE_SIGNATURE") != NULL) {
        char out[256];
        char *h_argv[] = { "hyprctl", "reload", NULL };
        int hrc = ib_capture_cmd(h_argv, out, sizeof(out));
        if (hrc == 0) {
            printf("  %s[ok]%s Hyprland configuration reloaded.\n",
                   color ? COL_SAGE : "", color ? COL_RST : "");
        } else {
            fprintf(stderr, "  [warn] hyprctl reload returned %d.\n", hrc);
            final_rc = 1;
        }
    } else {
        printf("  %s[skip]%s Hyprland session not detected in current environment.\n",
               color ? COL_MUTED : "", color ? COL_RST : "");
    }

    if (ib_cmd_exists("systemctl") && geteuid() != 0) {
        char out[256];
        char *dr_argv[] = { "systemctl", "--user", "daemon-reload", NULL };
        ib_capture_cmd(dr_argv, out, sizeof(out));

        char *qs_argv[] = { "systemctl", "--user", "restart", "ibasho-shell.service", NULL };
        int qrc = ib_capture_cmd(qs_argv, out, sizeof(out));
        if (qrc == 0) {
            printf("  %s[ok]%s QuickShell (ibasho-shell.service) restarted.\n",
                   color ? COL_SAGE : "", color ? COL_RST : "");
        } else {
            fprintf(stderr, "  [warn] systemctl --user restart ibasho-shell.service failed (%d).\n", qrc);
            final_rc = 1;
        }
    } else {
        printf("  %s[skip]%s Run 'ibasho-ctl reload' as your desktop user to restart QuickShell.\n",
               color ? COL_MUTED : "", color ? COL_RST : "");
    }

    if (final_rc == 0 && getenv("WAYLAND_DISPLAY") != NULL && ib_cmd_exists("notify-send")) {
        char *n_argv[] = { "notify-send", "居場所  IbashoOS", "Hyprland & QuickShell reloaded", NULL };
        ib_run_cmd(n_argv);
    }

    printf("\n");
    return final_rc;
}
