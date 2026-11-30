#ifndef IBASHO_CTL_H
#define IBASHO_CTL_H

#include <stdbool.h>
#include <stddef.h>

#define IBASHO_CTL_VERSION "0.2.0"

/* Wabi-Sabi / Everforest ANSI palette */
#define COL_GOLD   "\033[38;2;219;188;127m"
#define COL_SAGE   "\033[38;2;167;192;128m"
#define COL_TEXT   "\033[38;2;230;226;211m"
#define COL_MUTED  "\033[38;2;143;153;142m"
#define COL_TERRA  "\033[38;2;230;126;128m"
#define COL_RST    "\033[0m"

typedef struct {
    char vm_type[64];
    char form_factor[32];
    char gpu_arch[64];
    char gpu_stack[64];
    char gpu_pci_id[32];
    char hypr_profile[32];
    char hypr_env[512];
    char kernel_pkg[64];
    bool block_nvidia_open;
    bool zram_enabled;
    unsigned int zram_mb;
    unsigned int gpu_vram_mb;
} ib_hw_env_t;

/* util.c */
void ib_print_banner(const char *subtitle, bool color);
int  ib_read_kv_file(const char *path, const char *key, char *out, size_t out_size);
int  ib_load_hw_env(const char *path, ib_hw_env_t *out);
bool ib_file_exists(const char *path);
bool ib_cmd_exists(const char *cmd);
int  ib_run_cmd(char *const argv[]);
int  ib_capture_cmd(char *const argv[], char *buf, size_t buf_size);

/* Subcommands */
int cmd_status(bool color);
int cmd_doctor(bool color);
int cmd_update(int argc, char **argv, bool color);
int cmd_profile(int argc, char **argv, bool color);
int cmd_snap(int argc, char **argv, bool color);
int cmd_reload(int argc, char **argv, bool color);

#endif /* IBASHO_CTL_H */
