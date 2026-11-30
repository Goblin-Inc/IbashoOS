#!/usr/bin/env bash
# Validates all official-repo packages listed in profiles/*.list against pacman sync DBs (fast).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"

ib_info "Block devices:"
lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINTS

ib_enable_multilib /etc/pacman.conf
pacman -Sy --noconfirm >/dev/null

# Dump all package names + group names once (takes ~0.2s)
ALL_PKGS="$(mktemp)"
trap 'rm -f "$ALL_PKGS"' EXIT
{ pacman -Ssq; pacman -Sgq; } | sort -u > "$ALL_PKGS"

missing=0
for f in "$REPO_ROOT"/profiles/*.list; do
    [[ "$f" == *.aur.list ]] && continue
    echo "=== $(basename "$f") ==="
    while IFS= read -r pkg; do
        [[ -z "$pkg" ]] && continue
        if ! grep -Fxq "$pkg" "$ALL_PKGS"; then
            # Fallback check for virtual providers (pacman -Sdp / -Si)
            if ! pacman -Si "$pkg" >/dev/null 2>&1; then
                echo "  [MISSING] $pkg"
                missing=$((missing + 1))
            fi
        fi
    done < <(ib_read_pkg_list "$f")
done

if [[ "$missing" -eq 0 ]]; then
    ib_ok "All official-repo profile packages exist!"
else
    ib_warn "$missing package(s) missing from official repos."
    exit 1
fi
