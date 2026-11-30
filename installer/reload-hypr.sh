#!/usr/bin/env bash
set -euo pipefail

TARGET_USER="${1:-ibasho}"
UID_NUM="$(id -u "$TARGET_USER")"
SIG="$(ls -t "/run/user/${UID_NUM}/hypr/" 2>/dev/null | head -n1 || true)"

if [[ -z "$SIG" ]]; then
    echo "No running Hyprland instance found for $TARGET_USER."
    exit 0
fi

sudo -H -u "$TARGET_USER" \
    HYPRLAND_INSTANCE_SIGNATURE="$SIG" \
    XDG_RUNTIME_DIR="/run/user/${UID_NUM}" \
    WAYLAND_DISPLAY="wayland-1" \
    bash -c '
        hyprctl reload
        echo "=== HYPRCTL CONFIG ERRORS ==="
        hyprctl configerrors
        pkill -x waybar 2>/dev/null || true
        pkill -x quickshell 2>/dev/null || true
        pkill -x hyprpaper 2>/dev/null || true
        pkill -x swaybg 2>/dev/null || true
        pkill -x mako 2>/dev/null || true
        sleep 0.3
        hyprctl dispatch "hl.dsp.exec_cmd(\"QT_QUICK_BACKEND=software quickshell > /tmp/ibasho-quickshell.log 2>&1\")"
        hyprctl dispatch "hl.dsp.exec_cmd(\"ibasho-wallpaper --restore\")"
        hyprctl dispatch "hl.dsp.exec_cmd(\"mako\")"
        sleep 2.0
        echo "=== RUNNING SHELL DAEMONS ==="
        pgrep -a "quickshell|swaybg|mako" || true
        echo "=== QUICKSHELL LOG ==="
        cat /tmp/ibasho-quickshell.log 2>/dev/null || true
    ' </dev/null
