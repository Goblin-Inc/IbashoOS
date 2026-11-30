#!/usr/bin/env bash
# Loopback block-device verification suite for installer/lib/disk.sh
# Tests Windows NTFS protection, MSR/WinRE protection, 100 MiB EFI free-space guard (<15 MiB),
# and root/whole-disk exact byte size guards (<20 GiB / <10 GiB) WITHOUT touching host disks.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
# shellcheck source=../lib/common.sh
source "$REPO_ROOT/installer/lib/common.sh"
# shellcheck source=../lib/disk.sh
source "$REPO_ROOT/installer/lib/disk.sh"

[[ $EUID -eq 0 ]] || ib_die "Run test_disk_guards.sh as root (for losetup/mount on temp loopback image)."

TMPDIR_TEST="$(mktemp -d /tmp/ibasho-disk-test.XXXXXX)"
LOOP_DEV=""
LOOP_SMALL=""
MNT_TMP="$TMPDIR_TEST/mnt"
mkdir -p "$MNT_TMP"

cleanup() {
    umount "$MNT_TMP" 2>/dev/null || true
    [[ -n "$LOOP_DEV" ]] && losetup -d "$LOOP_DEV" 2>/dev/null || true
    [[ -n "$LOOP_SMALL" ]] && losetup -d "$LOOP_SMALL" 2>/dev/null || true
    rm -rf "$TMPDIR_TEST"
}
trap cleanup EXIT

PASS=0
FAIL=0

assert_fail() {
    local name="$1"
    shift
    if ( "$@" ) >/dev/null 2>&1; then
        echo "  [FAIL] $name: expected SAFETY STOP failure, but succeeded!" >&2
        FAIL=$((FAIL + 1))
    else
        echo "  [PASS] $name (blocked safely)"
        PASS=$((PASS + 1))
    fi
}

assert_pass() {
    local name="$1"
    shift
    if ( "$@" ) >/dev/null 2>&1; then
        echo "  [PASS] $name"
        PASS=$((PASS + 1))
    else
        echo "  [FAIL] $name: expected success, but failed!" >&2
        FAIL=$((FAIL + 1))
    fi
}

# Build sparse 25 GiB virtual dual-boot disk image (uses ~10 MB real host space!)
# p1: 100 MiB FAT32 Windows EFI
# p2: 16 MiB Microsoft Reserved (MSR)
# p3: 1 GiB Windows NTFS
# p4: 5 GiB small Linux ext4 (too small for both base=10G and all=20G)
# p5: 12 GiB medium Linux ext4 (OK for base=10G, too small for all=20G)
IMG_MAIN="$TMPDIR_TEST/dualboot.img"
truncate -s 25G "$IMG_MAIN"
LOOP_DEV="$(losetup --find --show --partscan "$IMG_MAIN")"

sgdisk --zap-all "$LOOP_DEV" >/dev/null
sgdisk -n 1:0:+100M -t 1:ef00 -c 1:"EFI system partition" "$LOOP_DEV" >/dev/null
sgdisk -n 2:0:+16M  -t 2:0c01 -c 2:"Microsoft reserved"   "$LOOP_DEV" >/dev/null
sgdisk -n 3:0:+1G   -t 3:0700 -c 3:"Windows 11"           "$LOOP_DEV" >/dev/null
sgdisk -n 4:0:+5G   -t 4:8300 -c 4:"SmallLinux"           "$LOOP_DEV" >/dev/null
sgdisk -n 5:0:+12G  -t 5:8300 -c 5:"BaseLinux"            "$LOOP_DEV" >/dev/null
partprobe "$LOOP_DEV" 2>/dev/null || partx -u "$LOOP_DEV" 2>/dev/null || true
udevadm settle

P1="$(ib_part_path "$LOOP_DEV" 1)"
P2="$(ib_part_path "$LOOP_DEV" 2)"
P3="$(ib_part_path "$LOOP_DEV" 3)"
P4="$(ib_part_path "$LOOP_DEV" 4)"
P5="$(ib_part_path "$LOOP_DEV" 5)"

mkfs.fat -F32 -n SYSTEM "$P1" >/dev/null
if command -v mkfs.ntfs >/dev/null 2>&1; then
    mkfs.ntfs -f -F -L "Windows 11" "$P3" >/dev/null
elif command -v mkntfs >/dev/null 2>&1; then
    mkntfs -f -F -L "Windows 11" "$P3" >/dev/null
else
    # Write a minimal valid NTFS VBR + MFT records 0..3 so libblkid detects TYPE=ntfs without mkntfs
    python3 -c "
import struct
b = bytearray(512)
b[0:3] = b'\xeb\x52\x90'
b[3:11] = b'NTFS    '
struct.pack_into('<H', b, 11, 512)
b[13] = 8
b[21] = 0xf8
struct.pack_into('<H', b, 24, 63)
struct.pack_into('<H', b, 26, 255)
struct.pack_into('<Q', b, 40, 2097151)
struct.pack_into('<Q', b, 48, 4)
struct.pack_into('<Q', b, 56, 2)
b[64] = 0xf6
b[68] = 1
b[510:512] = b'\x55\xaa'
rec = bytearray(1024)
rec[0:4] = b'FILE'
struct.pack_into('<H', rec, 4, 48)
struct.pack_into('<H', rec, 6, 3)
struct.pack_into('<H', rec, 20, 56)
struct.pack_into('<I', rec, 24, 64)
struct.pack_into('<I', rec, 28, 1024)
struct.pack_into('<I', rec, 56, 0xffffffff)
with open('$P3', 'r+b') as f:
    f.write(b)
    for off in (2 * 4096, 4 * 4096):
        for idx in range(4):
            f.seek(off + idx * 1024)
            f.write(rec)
"
fi
mkfs.ext4 -F -q "$P4" >/dev/null
mkfs.ext4 -F -q "$P5" >/dev/null
udevadm settle

# Populate fake Windows Boot Manager on 100 MiB EFI (still plenty of space: ~98 MiB free)
mount "$P1" "$MNT_TMP"
mkdir -p "$MNT_TMP/EFI/Microsoft/Boot"
printf "FAKE_WIN_EFI" > "$MNT_TMP/EFI/Microsoft/Boot/bootmgfw.efi"
umount "$MNT_TMP"

echo "-> Testing: Windows & MSR protection classifiers"
assert_pass "NTFS p3 tagged WINDOWS — PROTECTED" bash -c "source '$REPO_ROOT/installer/lib/common.sh'; source '$REPO_ROOT/installer/lib/disk.sh'; r=\$(ib_partition_protection_reason '$P3'); [[ \"\$r\" == 'WINDOWS — PROTECTED' ]]"
assert_pass "MSR p2 tagged WINDOWS — PROTECTED"  bash -c "source '$REPO_ROOT/installer/lib/common.sh'; source '$REPO_ROOT/installer/lib/disk.sh'; r=\$(ib_partition_protection_reason '$P2'); [[ \"\$r\" == 'WINDOWS — PROTECTED' ]]"
assert_pass "Disk detected as containing Windows" ib_disk_contains_windows "$LOOP_DEV"
assert_fail "Refuse formatting Windows NTFS p3 as root" ib_prepare_dualboot_partitions "$P3" "$P1" "all"
assert_fail "Refuse formatting MSR p2 as root"          ib_prepare_dualboot_partitions "$P2" "$P1" "all"
assert_fail "Refuse formatting EFI p1 as root"          ib_prepare_dualboot_partitions "$P1" "$P1" "all"
assert_fail "Refuse auto-wipe of disk with Windows"     ib_prepare_auto_wipe_disk "$LOOP_DEV" 0 "all"

echo "-> Testing: Exact byte/GiB root size guards"
assert_fail "Refuse 5 GiB p4 for 'all' (< 20 GiB)"  ib_check_target_size "$P4" "all" 0
assert_fail "Refuse 5 GiB p4 for 'base' (< 10 GiB)" ib_check_target_size "$P4" "base" 0
assert_fail "Refuse 12 GiB p5 for 'all' (< 20 GiB)" ib_check_target_size "$P5" "all" 0
assert_pass "Allow 12 GiB p5 for 'base' (>= 10 GiB)" ib_check_target_size "$P5" "base" 0

echo "-> Testing: 100 MiB Windows EFI free-space guard (>= 15 MiB)"
assert_pass "Allow 100 MiB EFI with ~98 MiB free & bootmgfw.efi" ib_check_efi_partition "$P1"

# Fill EFI partition so < 10 MiB remains free!
mount "$P1" "$MNT_TMP"
dd if=/dev/zero of="$MNT_TMP/fill.bin" bs=1M count=90 status=none || true
umount "$MNT_TMP"
assert_fail "Refuse 100 MiB EFI with < 15 MiB free" ib_check_efi_partition "$P1"
assert_fail "Dual-boot prepare stops BEFORE formatting p5 when EFI is full" ib_prepare_dualboot_partitions "$P5" "$P1" "base"

echo "-> Testing: Whole-disk small size guard (8 GiB < 10.5 GiB)"
IMG_SMALL="$TMPDIR_TEST/small8g.img"
truncate -s 8G "$IMG_SMALL"
LOOP_SMALL="$(losetup --find --show "$IMG_SMALL")"
assert_fail "Refuse 8 GiB whole disk for 'base'" ib_check_target_size "$LOOP_SMALL" "base" 1
assert_fail "Refuse 8 GiB whole disk for 'all'"  ib_check_target_size "$LOOP_SMALL" "all" 1

echo ""
echo "Disk safety test results: $PASS passed, $FAIL failed."
[ "$FAIL" -eq 0 ]
