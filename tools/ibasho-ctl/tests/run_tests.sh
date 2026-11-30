#!/bin/sh
set -eu

BIN="${1:-./ibasho-ctl}"
TMPHOME="$(mktemp -d)"
trap 'rm -rf "$TMPHOME"' EXIT

mkdir -p "$TMPHOME/.config/hypr"

PASS=0
FAIL=0

check_contains() {
    name="$1"
    haystack="$2"
    needle="$3"
    case "$haystack" in
        *"$needle"*) PASS=$((PASS + 1)) ;;
        *)
            echo "  [FAIL] $name: expected '$needle'" >&2
            FAIL=$((FAIL + 1))
            ;;
    esac
}

echo "-> Testing: version & help"
v="$("$BIN" version)"
check_contains "version" "$v" "ibasho-ctl 0.2.0"
h="$("$BIN" --no-color help)"
check_contains "help" "$h" "doctor"
check_contains "help-restore" "$h" "restore"
check_contains "help-reload" "$h" "reload"

echo "-> Testing: status"
s="$("$BIN" --no-color status)"
check_contains "status-os" "$s" "IbashoOS"
check_contains "status-zram" "$s" "ZRAM"

echo "-> Testing: doctor"
d="$("$BIN" --no-color doctor)"
check_contains "doctor-summary" "$d" "Summary:"
check_contains "doctor-systemd" "$d" "Systemd health: 0 failed units"

echo "-> Testing: update --dry-run"
u="$("$BIN" --no-color update --dry-run)"
check_contains "update-dry" "$u" "Timeshift snapshot"
check_contains "update-pacman" "$u" "pacman -Syu"

echo "-> Testing: profile switcher (isolated HOME)"
p1="$(HOME="$TMPHOME" "$BIN" --no-color profile cozy-lite)"
check_contains "profile-lite" "$p1" "Switched Hyprland profile to 'cozy-lite'"
grep -q "cozy-lite" "$TMPHOME/.config/hypr/ibasho_hw.lua" && PASS=$((PASS + 1)) || FAIL=$((FAIL + 1))

p2="$(HOME="$TMPHOME" "$BIN" --no-color profile cozy-full)"
check_contains "profile-full" "$p2" "Switched Hyprland profile to 'cozy-full'"
grep -q "passes   = 2" "$TMPHOME/.config/hypr/ibasho_hw.lua" && PASS=$((PASS + 1)) || FAIL=$((FAIL + 1))

echo "-> Testing: snap restore --dry-run & input validation"
sr1="$("$BIN" --no-color snap restore 2026-11-30_21-15-00 --dry-run)"
check_contains "snap-restore-dry" "$sr1" "--restore --snapshot 2026-11-30_21-15-00 --skip-grub"

sr2="$("$BIN" --no-color snap restore 2026-11-30_21-15-00 --reinstall-grub --dry-run)"
check_contains "snap-restore-grub" "$sr2" "--restore --snapshot 2026-11-30_21-15-00 --yes"

for bad_snap in "../etc/passwd" "foo;rm -rf /" "--delete-all" "snap with space"; do
    if "$BIN" --no-color snap restore "$bad_snap" --dry-run >/dev/null 2>&1; then
        echo "  [FAIL] snap restore should reject bad name '$bad_snap'" >&2
        FAIL=$((FAIL + 1))
    else
        PASS=$((PASS + 1))
    fi
done

echo "-> Testing: reload --dry-run"
rl="$("$BIN" --no-color reload --dry-run)"
check_contains "reload-hypr" "$rl" "hyprctl reload"
check_contains "reload-qs" "$rl" "ibasho-shell.service"

echo "-> Testing: invalid command rejection"
if "$BIN" --no-color nonexistent >/dev/null 2>&1; then
    echo "  [FAIL] invalid command should exit non-zero" >&2
    FAIL=$((FAIL + 1))
else
    PASS=$((PASS + 1))
fi

echo ""
echo "Results: $PASS passed, $FAIL failed."
[ "$FAIL" -eq 0 ]
