#include "ibasho_ctl.h"

#include <ctype.h>
#include <errno.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

void ib_print_banner(const char *subtitle, bool color) {
    if (color) {
        printf("\n%s  居場所  %sIbashoOS%s  %s·  %s%s\n",
               COL_GOLD, COL_TEXT, COL_RST, COL_MUTED, subtitle, COL_RST);
        printf("%s  ──────────────────────────────────────────────────────%s\n",
               COL_MUTED, COL_RST);
    } else {
        printf("\n  居場所  IbashoOS  ·  %s\n", subtitle);
        printf("  ──────────────────────────────────────────────────────\n");
    }
}

bool ib_file_exists(const char *path) {
    struct stat st;
    return (path && stat(path, &st) == 0);
}

bool ib_cmd_exists(const char *cmd) {
    if (!cmd || !*cmd) return false;
    if (strchr(cmd, '/')) {
        return access(cmd, X_OK) == 0;
    }
    const char *path_env = getenv("PATH");
    if (!path_env) path_env = "/usr/local/bin:/usr/bin:/bin";

    char buf[1024];
    const char *p = path_env;
    while (*p) {
        const char *colon = strchr(p, ':');
        size_t len = colon ? (size_t)(colon - p) : strlen(p);
        if (len > 0 && len + strlen(cmd) + 2 < sizeof(buf)) {
            snprintf(buf, sizeof(buf), "%.*s/%s", (int)len, p, cmd);
            if (access(buf, X_OK) == 0) return true;
        }
        if (!colon) break;
        p = colon + 1;
    }
    return false;
}

static void trim_quotes_and_ws(char *s) {
    size_t len = strlen(s);
    while (len > 0 && isspace((unsigned char)s[len - 1])) s[--len] = '\0';
    char *start = s;
    while (*start && isspace((unsigned char)*start)) ++start;
    if (start != s) memmove(s, start, strlen(start) + 1);
    len = strlen(s);
    if (len >= 2 && ((s[0] == '"' && s[len - 1] == '"') ||
                     (s[0] == '\'' && s[len - 1] == '\''))) {
        s[len - 1] = '\0';
        memmove(s, s + 1, len - 1);
    }
}

int ib_read_kv_file(const char *path, const char *key, char *out, size_t out_size) {
    FILE *f = fopen(path, "r");
    if (!f) return -1;

    size_t klen = strlen(key);
    char line[1024];
    int found = -1;

    while (fgets(line, sizeof(line), f)) {
        char *p = line;
        while (*p && isspace((unsigned char)*p)) ++p;
        if (*p == '#' || *p == '\0') continue;

        if (strncmp(p, key, klen) == 0 && p[klen] == '=') {
            char *val = p + klen + 1;
            trim_quotes_and_ws(val);
            snprintf(out, out_size, "%s", val);
            found = 0;
            break;
        }
    }

    fclose(f);
    return found;
}

int ib_load_hw_env(const char *path, ib_hw_env_t *out) {
    memset(out, 0, sizeof(*out));
    snprintf(out->vm_type, sizeof(out->vm_type), "unknown");
    snprintf(out->form_factor, sizeof(out->form_factor), "desktop");
    snprintf(out->gpu_arch, sizeof(out->gpu_arch), "unknown");
    snprintf(out->gpu_stack, sizeof(out->gpu_stack), "unknown");
    snprintf(out->hypr_profile, sizeof(out->hypr_profile), "cozy-lite");

    if (!ib_file_exists(path)) return -1;

    ib_read_kv_file(path, "IBASHO_VM_TYPE", out->vm_type, sizeof(out->vm_type));
    ib_read_kv_file(path, "IBASHO_FORM_FACTOR", out->form_factor, sizeof(out->form_factor));
    ib_read_kv_file(path, "IBASHO_GPU_ARCH", out->gpu_arch, sizeof(out->gpu_arch));
    ib_read_kv_file(path, "IBASHO_GPU_STACK", out->gpu_stack, sizeof(out->gpu_stack));
    ib_read_kv_file(path, "IBASHO_GPU_PCI_ID", out->gpu_pci_id, sizeof(out->gpu_pci_id));
    ib_read_kv_file(path, "IBASHO_HYPR_PROFILE", out->hypr_profile, sizeof(out->hypr_profile));
    ib_read_kv_file(path, "IBASHO_HYPR_ENV", out->hypr_env, sizeof(out->hypr_env));
    ib_read_kv_file(path, "IBASHO_KERNEL_PKG", out->kernel_pkg, sizeof(out->kernel_pkg));

    char tmp[32];
    if (ib_read_kv_file(path, "IBASHO_BLOCK_NVIDIA_OPEN", tmp, sizeof(tmp)) == 0) {
        out->block_nvidia_open = (strcmp(tmp, "1") == 0);
    }
    if (ib_read_kv_file(path, "IBASHO_ZRAM_ENABLE", tmp, sizeof(tmp)) == 0) {
        out->zram_enabled = (strcmp(tmp, "1") == 0);
    }
    if (ib_read_kv_file(path, "IBASHO_ZRAM_MB", tmp, sizeof(tmp)) == 0) {
        out->zram_mb = (unsigned int)strtoul(tmp, NULL, 10);
    }
    if (ib_read_kv_file(path, "IBASHO_GPU_VRAM_MB", tmp, sizeof(tmp)) == 0) {
        out->gpu_vram_mb = (unsigned int)strtoul(tmp, NULL, 10);
    }
    return 0;
}

int ib_run_cmd(char *const argv[]) {
    struct sigaction sa_ign, old_int, old_quit;
    memset(&sa_ign, 0, sizeof(sa_ign));
    sa_ign.sa_handler = SIG_IGN;
    sigemptyset(&sa_ign.sa_mask);

    bool saved_int  = (sigaction(SIGINT,  &sa_ign, &old_int)  == 0);
    bool saved_quit = (sigaction(SIGQUIT, &sa_ign, &old_quit) == 0);

    pid_t pid = fork();
    if (pid < 0) {
        if (saved_int)  sigaction(SIGINT,  &old_int,  NULL);
        if (saved_quit) sigaction(SIGQUIT, &old_quit, NULL);
        return -1;
    }
    if (pid == 0) {
        if (saved_int)  sigaction(SIGINT,  &old_int,  NULL);
        if (saved_quit) sigaction(SIGQUIT, &old_quit, NULL);
        execvp(argv[0], argv);
        _exit(127);
    }

    int status = 0;
    pid_t w;
    do {
        w = waitpid(pid, &status, 0);
    } while (w < 0 && errno == EINTR);

    if (saved_int)  sigaction(SIGINT,  &old_int,  NULL);
    if (saved_quit) sigaction(SIGQUIT, &old_quit, NULL);

    if (w < 0) return -1;
    if (WIFEXITED(status)) return WEXITSTATUS(status);
    if (WIFSIGNALED(status)) return 128 + WTERMSIG(status);
    return 1;
}

int ib_capture_cmd(char *const argv[], char *buf, size_t buf_size) {
    if (!buf || buf_size == 0) return -1;
    buf[0] = '\0';

    int pipefd[2];
    if (pipe(pipefd) != 0) return -1;

    pid_t pid = fork();
    if (pid < 0) {
        close(pipefd[0]);
        close(pipefd[1]);
        return -1;
    }
    if (pid == 0) {
        close(pipefd[0]);
        dup2(pipefd[1], STDOUT_FILENO);
        dup2(pipefd[1], STDERR_FILENO);
        close(pipefd[1]);
        execvp(argv[0], argv);
        _exit(127);
    }

    close(pipefd[1]);
    size_t total = 0;
    while (total + 1 < buf_size) {
        ssize_t n = read(pipefd[0], buf + total, buf_size - 1 - total);
        if (n < 0) {
            if (errno == EINTR) continue;
            break;
        }
        if (n == 0) break;
        total += (size_t)n;
    }
    buf[total] = '\0';
    close(pipefd[0]);

    int status = 0;
    pid_t w;
    do {
        w = waitpid(pid, &status, 0);
    } while (w < 0 && errno == EINTR);

    if (w < 0) return -1;
    if (WIFEXITED(status)) return WEXITSTATUS(status);
    if (WIFSIGNALED(status)) return 128 + WTERMSIG(status);
    return 1;
}
