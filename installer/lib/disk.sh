#!/usr/bin/env bash
# Safe disk & partition handling for IbashoOS (ext4 + GRUB + Windows dual-boot safe)
# Parses lsblk -P -b cleanly across /dev/sdX, /dev/nvme*, /dev/vd*, /dev/mmcblk*, /dev/loop*.

set -euo pipefail

readonly IB_MIB_BYTES=1048576
readonly IB_GIB_BYTES=1073741824
readonly IB_MIN_ROOT_FULL_GIB=20
readonly IB_MIN_ROOT_BASE_GIB=10
readonly IB_MIN_EFI_FREE_MIB=15

ib_part_path() {
    local disk="$1"
    local num="$2"
    if [[ "$disk" =~ (nvme|mmcblk|loop) ]]; then
        printf "%sp%s" "$disk" "$num"
    else
        printf "%s%s" "$disk" "$num"
    fi
}

# Safe parser for `lsblk -P` key="value" output without eval (immune to spaces/metachars in labels)
ib_lsblk_get() {
    local line="$1"
    local key="$2"
    if [[ "$line" =~ (^|[[:space:]])${key}=\"([^\"]*)\" ]]; then
        printf '%s' "${BASH_REMATCH[2]}"
    fi
}

ib_format_bytes_gib() {
    local bytes="${1:-0}"
    awk -v b="$bytes" 'BEGIN { printf "%.1f GiB", b / 1073741824.0 }'
}

ib_format_bytes_mib() {
    local bytes="${1:-0}"
    awk -v b="$bytes" 'BEGIN { printf "%.1f MiB", b / 1048576.0 }'
}

ib_format_size_human() {
    local bytes="${1:-0}"
    if (( bytes >= IB_GIB_BYTES )); then
        ib_format_bytes_gib "$bytes"
    else
        ib_format_bytes_mib "$bytes"
    fi
}

ib_min_root_gib_for_profiles() {
    local profiles="${1:-all}"
    local cleaned="${profiles// /}"
    if [[ "$cleaned" == "base" ]]; then
        printf "%d" "$IB_MIN_ROOT_BASE_GIB"
    else
        printf "%d" "$IB_MIN_ROOT_FULL_GIB"
    fi
}

ib_device_size_bytes() {
    local dev="$1"
    local sz=""
    sz="$(lsblk -bdno SIZE "$dev" 2>/dev/null | head -n1 | tr -d '[:space:]' || true)"
    if [[ ! "$sz" =~ ^[0-9]+$ ]]; then
        sz="$(blockdev --getsize64 "$dev" 2>/dev/null | tr -d '[:space:]' || true)"
    fi
    if [[ ! "$sz" =~ ^[0-9]+$ ]]; then
        ib_die "Could not determine exact byte size of block device '$dev'."
    fi
    printf "%s" "$sz"
}

ib_live_disk_name() {
    local src=""
    src="$(findmnt -rn -o SOURCE /run/archiso/bootmnt 2>/dev/null | head -n1 || true)"
    [[ -n "$src" ]] || return 0
    local pk=""
    pk="$(lsblk -no PKNAME "$src" 2>/dev/null | head -n1 | tr -d '[:space:]' || true)"
    if [[ -n "$pk" ]]; then
        printf "%s" "$pk"
    else
        lsblk -no KNAME "$src" 2>/dev/null | head -n1 | tr -d '[:space:]' || true
    fi
}

ib_detect_fstype() {
    local dev="$1"
    local fs="${2:-}"
    if [[ -z "$fs" ]]; then
        fs="$(blkid -o value -s TYPE "$dev" 2>/dev/null | head -n1 || true)"
    fi
    printf "%s" "${fs,,}"
}

ib_is_efi_partition_meta() {
    local fstype="${1,,}"
    local parttype="${2,,}"
    local parttypename="${3,,}"

    [[ "$fstype" == "vfat" ]] || return 1
    if [[ "$parttype" == "c12a7328-f81f-11d2-ba4b-00a0c93ec93b" || \
          "$parttype" == "0xef" || \
          "$parttypename" == *"efi"* ]]; then
        return 0
    fi
    return 1
}

# Prints protection reason and returns 0 if partition MUST NOT be formatted as Linux root; returns 1 if safe.
ib_partition_protection_reason() {
    local part="$1"
    local line=""
    line="$(lsblk -P -b -d -o PATH,PKNAME,TYPE,FSTYPE,PARTTYPE,PARTTYPENAME,MOUNTPOINT "$part" 2>/dev/null | head -n1 || true)"

    local fstype parttype parttypename mountpoint pkname live_disk
    fstype="$(ib_detect_fstype "$part" "$(ib_lsblk_get "$line" "FSTYPE")")"
    parttype="$(ib_lsblk_get "$line" "PARTTYPE")"
    parttype="${parttype,,}"
    parttypename="$(ib_lsblk_get "$line" "PARTTYPENAME")"
    parttypename="${parttypename,,}"
    mountpoint="$(ib_lsblk_get "$line" "MOUNTPOINT")"
    pkname="$(ib_lsblk_get "$line" "PKNAME")"
    live_disk="$(ib_live_disk_name)"

    if [[ "$mountpoint" == /run/archiso* ]] || [[ -n "$live_disk" && "$pkname" == "$live_disk" ]]; then
        printf "LIVECD — PROTECTED"
        return 0
    fi

    case "$fstype" in
        ntfs|ntfs3|bitlocker)
            printf "WINDOWS — PROTECTED"
            return 0
            ;;
    esac

    case "$parttype" in
        e3c9e316-0b5c-4db8-817d-f92df00215ae|\
        de94bba4-06d1-4d40-a16a-bfd50179d6ac|\
        5808c8aa-7e8f-42e0-85d2-e1e90434cfb3|\
        af9b60a0-1431-4f62-bc68-3311714a69ad)
            printf "WINDOWS — PROTECTED"
            return 0
            ;;
    esac

    if [[ "$parttypename" == *"microsoft reserved"* || "$parttypename" == *"windows recovery"* ]]; then
        printf "WINDOWS — PROTECTED"
        return 0
    fi

    return 1
}

ib_disk_contains_windows() {
    local disk="$1"
    local line=""
    while IFS= read -r line; do
        [[ -z "$line" ]] && continue
        local ptype path
        ptype="$(ib_lsblk_get "$line" "TYPE")"
        path="$(ib_lsblk_get "$line" "PATH")"
        [[ "$ptype" == "part" && -n "$path" ]] || continue
        local reason=""
        if reason="$(ib_partition_protection_reason "$path")"; then
            if [[ "$reason" == WINDOWS* ]]; then
                return 0
            fi
        fi
    done < <(lsblk -P -b -o PATH,TYPE "$disk" 2>/dev/null || true)
    return 1
}

ib_disk_is_live_media() {
    local disk="$1"
    local live_disk kname
    live_disk="$(ib_live_disk_name)"
    [[ -n "$live_disk" ]] || return 1
    kname="$(lsblk -dno KNAME "$disk" 2>/dev/null | head -n1 | tr -d '[:space:]' || true)"
    [[ "$kname" == "$live_disk" ]]
}

ib_check_target_size() {
    local dev="$1"
    local profiles="${2:-all}"
    local is_whole_disk="${3:-0}"

    local size_bytes min_gib min_bytes
    size_bytes="$(ib_device_size_bytes "$dev")"
    min_gib="$(ib_min_root_gib_for_profiles "$profiles")"

    if [[ "$is_whole_disk" == "1" ]]; then
        # Whole disk needs 512 MiB for EFI + minimum root size
        min_bytes=$(( min_gib * IB_GIB_BYTES + 512 * IB_MIB_BYTES ))
    else
        min_bytes=$(( min_gib * IB_GIB_BYTES ))
    fi

    if (( size_bytes < min_bytes )); then
        local need_str
        need_str="$(ib_format_bytes_gib "$min_bytes")"
        ib_die "SAFETY STOP: Target '$dev' is only $(ib_format_bytes_gib "$size_bytes"), but profiles '$profiles' require at least ${need_str}. Partition table and data were NOT modified."
    fi

    ib_ok "Space check passed: $dev is $(ib_format_bytes_gib "$size_bytes") (minimum $(ib_format_bytes_gib "$min_bytes"))."
}

ib_check_efi_partition() {
    local efi_part="$1"

    [[ -b "$efi_part" ]] || ib_die "EFI partition '$efi_part' is not a valid block device."

    local dev_type efi_fs
    dev_type="$(lsblk -dno TYPE "$efi_part" 2>/dev/null | head -n1 | tr -d '[:space:]' || true)"
    if [[ "$dev_type" != "part" ]]; then
        ib_die "SAFETY STOP: '$efi_part' has type '${dev_type:-unknown}' (expected a partition, e.g. /dev/sda1 or /dev/nvme0n1p1)."
    fi

    efi_fs="$(ib_detect_fstype "$efi_part")"
    if [[ "$efi_fs" != "vfat" ]]; then
        ib_die "SAFETY STOP: EFI partition '$efi_part' is '${efi_fs:-unformatted}' (expected FAT32/vfat). Nothing was modified."
    fi

    local existing_mnt="" tmp_mnt="" check_dir="" mounted_here=0
    existing_mnt="$(findmnt -rn -o TARGET "$efi_part" 2>/dev/null | head -n1 || true)"

    if [[ -n "$existing_mnt" ]]; then
        check_dir="$existing_mnt"
    else
        tmp_mnt="$(mktemp -d /tmp/ibasho-efi-check.XXXXXX)"
        if ! mount -o ro "$efi_part" "$tmp_mnt" 2>/dev/null; then
            rmdir "$tmp_mnt" 2>/dev/null || true
            ib_die "SAFETY STOP: Could not mount EFI partition '$efi_part' read-only to verify free space. Nothing was modified."
        fi
        mounted_here=1
        check_dir="$tmp_mnt"
    fi

    local df_line avail_bytes total_bytes has_win_boot=0
    df_line="$(df -B1 --output=avail,size "$check_dir" 2>/dev/null | tail -n1 || true)"
    avail_bytes="$(awk '{print $1}' <<< "$df_line")"
    total_bytes="$(awk '{print $2}' <<< "$df_line")"

    if [[ -f "$check_dir/EFI/Microsoft/Boot/bootmgfw.efi" ]]; then
        has_win_boot=1
    fi

    if [[ "$mounted_here" == "1" ]]; then
        umount "$tmp_mnt" 2>/dev/null || true
        rmdir "$tmp_mnt" 2>/dev/null || true
    fi

    if [[ ! "$avail_bytes" =~ ^[0-9]+$ || ! "$total_bytes" =~ ^[0-9]+$ ]]; then
        ib_die "SAFETY STOP: Could not measure free space on EFI partition '$efi_part'. Nothing was modified."
    fi

    if [[ "$has_win_boot" == "1" ]]; then
        ib_ok "Windows Boot Manager detected on $efi_part (EFI/Microsoft will be preserved intact)."
    fi

    local min_efi_bytes=$(( IB_MIN_EFI_FREE_MIB * IB_MIB_BYTES ))
    if (( avail_bytes < min_efi_bytes )); then
        ib_die "SAFETY STOP: EFI partition '$efi_part' has only $(ib_format_bytes_mib "$avail_bytes") free out of $(ib_format_bytes_mib "$total_bytes") (need at least ${IB_MIN_EFI_FREE_MIB} MiB free for GRUB). Nothing was formatted or modified."
    fi

    ib_ok "EFI space check passed: $(ib_format_bytes_mib "$avail_bytes") free on $efi_part (total $(ib_format_bytes_mib "$total_bytes"), need >= ${IB_MIN_EFI_FREE_MIB} MiB)."
}

ib_unmount_target() {
    if mountpoint -q /mnt/boot/efi 2>/dev/null; then
        umount /mnt/boot/efi
    fi
    if mountpoint -q /mnt 2>/dev/null; then
        umount -R /mnt
    fi
}

ib_prepare_dualboot_partitions() {
    local root_part="$1"
    local efi_part="$2"
    local profiles="${3:-all}"

    [[ -b "$root_part" ]] || ib_die "Root partition '$root_part' is not a valid block device."
    [[ -b "$efi_part"  ]] || ib_die "EFI partition '$efi_part' is not a valid block device."
    [[ "$root_part" != "$efi_part" ]] || ib_die "Root and EFI partitions must be different!"

    local root_type
    root_type="$(lsblk -dno TYPE "$root_part" 2>/dev/null | head -n1 | tr -d '[:space:]' || true)"
    if [[ "$root_type" != "part" ]]; then
        ib_die "SAFETY STOP: Root target '$root_part' has type '${root_type:-unknown}' (expected a partition)."
    fi

    # 1. Hard guard against Windows / Recovery / MSR / LiveCD partitions
    local protect_reason=""
    if protect_reason="$(ib_partition_protection_reason "$root_part")"; then
        ib_die "SAFETY STOP: '$root_part' is marked [$protect_reason]! Refusing to format it."
    fi

    # 2. Hard guard against accidentally formatting an EFI System Partition as root
    local root_meta root_fs root_ptype root_ptname
    root_meta="$(lsblk -P -b -d -o FSTYPE,PARTTYPE,PARTTYPENAME "$root_part" 2>/dev/null | head -n1 || true)"
    root_fs="$(ib_detect_fstype "$root_part" "$(ib_lsblk_get "$root_meta" "FSTYPE")")"
    root_ptype="$(ib_lsblk_get "$root_meta" "PARTTYPE")"
    root_ptname="$(ib_lsblk_get "$root_meta" "PARTTYPENAME")"
    if ib_is_efi_partition_meta "$root_fs" "$root_ptype" "$root_ptname"; then
        ib_die "SAFETY STOP: '$root_part' is an EFI System Partition (FAT32)! Pass it to --efi, not --existing-root."
    fi

    # 3. Exact byte/MiB space guards BEFORE formatting or modifying anything
    ib_check_target_size "$root_part" "$profiles" 0
    ib_check_efi_partition "$efi_part"

    ib_unmount_target
    ib_info "Dual-boot safe mode: formatting ONLY root partition $root_part as ext4..."
    mkfs.ext4 -F -L IBASHO_ROOT "$root_part"

    ib_info "Mounting $root_part -> /mnt and existing EFI $efi_part -> /mnt/boot/efi (untouched)..."
    mount "$root_part" /mnt
    mkdir -p /mnt/boot/efi
    mount "$efi_part" /mnt/boot/efi
    ib_ok "Dual-boot partitions mounted safely."
}

ib_prepare_auto_wipe_disk() {
    local disk="$1"
    local force_wipe="${2:-0}"
    local profiles="${3:-all}"

    [[ -b "$disk" ]] || ib_die "Target disk '$disk' is not a valid block device."

    local disk_type
    disk_type="$(lsblk -dno TYPE "$disk" 2>/dev/null | head -n1 | tr -d '[:space:]' || true)"
    if [[ "$disk_type" != "disk" && "$disk_type" != "loop" ]]; then
        ib_die "SAFETY STOP: '$disk' has type '${disk_type:-unknown}' (expected a whole disk like /dev/sda or /dev/nvme0n1)."
    fi

    if ib_disk_is_live_media "$disk"; then
        ib_die "SAFETY STOP: '$disk' is the running IbashoOS LiveCD/LiveUSB! Refusing to wipe installation media."
    fi

    # Safety check: refuse to wipe any disk containing Windows partitions unless --force-wipe
    if [[ "$force_wipe" != "1" ]]; then
        if ib_disk_contains_windows "$disk"; then
            ib_die "SAFETY STOP: Disk '$disk' contains a Windows partition! Use --existing-root + --efi for dual-boot, or pass --force-wipe if you truly want to erase the entire disk."
        fi
    fi

    # Exact byte size guard BEFORE wiping partition table
    ib_check_target_size "$disk" "$profiles" 1

    ib_unmount_target
    ib_info "Creating clean GPT layout on $disk (512 MiB EFI + ext4 root)..."
    wipefs -af "$disk"
    sgdisk --zap-all "$disk"
    sgdisk -n 1:0:+512M -t 1:ef00 -c 1:IBASHO_EFI "$disk"
    sgdisk -n 2:0:0     -t 2:8300 -c 2:IBASHO_ROOT "$disk"
    partprobe "$disk" 2>/dev/null || partx -u "$disk" 2>/dev/null || true
    udevadm settle

    local efi_part root_part
    efi_part="$(ib_part_path "$disk" 1)"
    root_part="$(ib_part_path "$disk" 2)"

    [[ -b "$efi_part"  ]] || ib_die "EFI partition '$efi_part' did not appear after partitioning."
    [[ -b "$root_part" ]] || ib_die "Root partition '$root_part' did not appear after partitioning."

    ib_info "Formatting $efi_part (FAT32) and $root_part (ext4)..."
    mkfs.fat -F32 -n IBASHO_EFI "$efi_part"
    mkfs.ext4 -F -L IBASHO_ROOT "$root_part"

    mount "$root_part" /mnt
    mkdir -p /mnt/boot/efi
    mount "$efi_part" /mnt/boot/efi
    ib_ok "Disk $disk partitioned and mounted at /mnt."
}

# =============================================================================
# Smart Interactive Numbered Selectors (for ibasho-install-wizard.sh)
# =============================================================================

# Sets IB_SELECTED_DISK (whole disk for Mode 1)
ib_select_whole_disk() {
    local profiles="${1:-all}"
    local min_gib min_bytes
    min_gib="$(ib_min_root_gib_for_profiles "$profiles")"
    min_bytes=$(( min_gib * IB_GIB_BYTES + 512 * IB_MIB_BYTES ))

    local -a DISK_PATHS=()
    local -a DISK_SIZES=()
    local -a DISK_WIN=()

    ib_banner "Select Whole Disk to Wipe (Mode 1)"
    printf "  Minimum required size for '%s': %s\n\n" "$profiles" "$(ib_format_bytes_gib "$min_bytes")"

    local idx=0
    local line=""
    while IFS= read -r line; do
        [[ -z "$line" ]] && continue
        local dtype path size model tran
        dtype="$(ib_lsblk_get "$line" "TYPE")"
        path="$(ib_lsblk_get "$line" "PATH")"
        size="$(ib_lsblk_get "$line" "SIZE")"
        model="$(ib_lsblk_get "$line" "MODEL")"
        tran="$(ib_lsblk_get "$line" "TRAN")"

        [[ "$dtype" == "disk" && -n "$path" ]] || continue
        [[ "$path" == /dev/zram* ]] && continue
        ib_disk_is_live_media "$path" && continue

        idx=$((idx + 1))
        DISK_PATHS+=("$path")
        DISK_SIZES+=("${size:-0}")

        local tag=""
        local has_win=0
        if ib_disk_contains_windows "$path"; then
            has_win=1
            tag="${C_RED}[CONTAINS WINDOWS — PROTECTED]${C_RST}"
        elif (( ${size:-0} < min_bytes )); then
            tag="${C_RED}[TOO SMALL]${C_RST}"
        else
            tag="${C_MOSS}[READY]${C_RST}"
        fi
        DISK_WIN+=("$has_win")

        printf "  %b[%d]%b %-16s %10s  %-22s %-6s %b\n" \
            "$C_GOLD" "$idx" "$C_RST" \
            "$path" "$(ib_format_size_human "${size:-0}")" \
            "${model:-Disk}" "${tran:-}" "$tag"
    done < <(lsblk -P -b -d -o PATH,SIZE,TYPE,MODEL,TRAN 2>/dev/null || true)

    if (( ${#DISK_PATHS[@]} == 0 )); then
        ib_die "No installable disks found!"
    fi

    echo ""
    while true; do
        local choice=""
        read -r -p "Select disk number [1-${#DISK_PATHS[@]}] (or 'q' to cancel): " choice
        choice="${choice//[[:space:]]/}"
        [[ "$choice" == "q" || "$choice" == "Q" ]] && ib_die "Installation cancelled by user."

        if [[ ! "$choice" =~ ^[0-9]+$ ]] || (( choice < 1 || choice > ${#DISK_PATHS[@]} )); then
            ib_warn "Please enter a valid number between 1 and ${#DISK_PATHS[@]}."
            continue
        fi

        local sel_idx=$((choice - 1))
        local sel_disk="${DISK_PATHS[$sel_idx]}"
        local sel_size="${DISK_SIZES[$sel_idx]}"
        local sel_win="${DISK_WIN[$sel_idx]}"

        if [[ "$sel_win" == "1" ]]; then
            ib_warn "Disk '$sel_disk' contains Windows! Use Dual-boot mode to keep Windows safe, or choose another disk."
            continue
        fi
        if (( sel_size < min_bytes )); then
            ib_warn "Disk '$sel_disk' is only $(ib_format_bytes_gib "$sel_size") (need >= $(ib_format_bytes_gib "$min_bytes")). Choose a larger disk."
            continue
        fi

        IB_SELECTED_DISK="$sel_disk"
        ib_ok "Selected target disk: $IB_SELECTED_DISK ($(ib_format_bytes_gib "$sel_size"))"
        return 0
    done
}

# Sets IB_SELECTED_ROOT and IB_SELECTED_EFI (for Mode 2 dual-boot safe install)
ib_select_dualboot_partitions() {
    local profiles="${1:-all}"
    local min_gib min_bytes
    min_gib="$(ib_min_root_gib_for_profiles "$profiles")"
    min_bytes=$(( min_gib * IB_GIB_BYTES ))

    local -a PART_PATHS=()
    local -a PART_SIZES=()
    local -a PART_PROTECTED=()
    local -a PART_IS_EFI=()
    local -a EFI_CANDIDATES=()

    ib_banner "Dual-Boot Partition Selector (Mode 2 — Windows Protected)"
    printf "  Minimum root partition size for '%s': %d.0 GiB | Minimum EFI free space: %d MiB\n\n" \
        "$profiles" "$min_gib" "$IB_MIN_EFI_FREE_MIB"

    local idx=0
    local line=""
    while IFS= read -r line; do
        [[ -z "$line" ]] && continue
        local ptype path size fstype parttype parttypename label
        ptype="$(ib_lsblk_get "$line" "TYPE")"
        path="$(ib_lsblk_get "$line" "PATH")"
        size="$(ib_lsblk_get "$line" "SIZE")"
        fstype="$(ib_detect_fstype "$path" "$(ib_lsblk_get "$line" "FSTYPE")")"
        parttype="$(ib_lsblk_get "$line" "PARTTYPE")"
        parttypename="$(ib_lsblk_get "$line" "PARTTYPENAME")"
        label="$(ib_lsblk_get "$line" "LABEL")"

        [[ "$ptype" == "part" && -n "$path" ]] || continue

        local protect_reason="" is_prot=0 is_efi=0 tag=""
        if protect_reason="$(ib_partition_protection_reason "$path")"; then
            [[ "$protect_reason" == LIVECD* ]] && continue
            is_prot=1
            tag="${C_RED}[${protect_reason}]${C_RST}"
        elif ib_is_efi_partition_meta "$fstype" "$parttype" "$parttypename"; then
            is_efi=1
            EFI_CANDIDATES+=("$path")
            tag="${C_GOLD}[EFI SYSTEM — FAT32]${C_RST}"
        elif (( ${size:-0} < min_bytes )); then
            tag="${C_DIM}[TOO SMALL < ${min_gib} GiB]${C_RST}"
        elif [[ -z "$fstype" ]]; then
            tag="${C_MOSS}[UNFORMATTED / READY]${C_RST}"
        else
            tag="${C_MOSS}[LINUX / READY]${C_RST}"
        fi

        idx=$((idx + 1))
        PART_PATHS+=("$path")
        PART_SIZES+=("${size:-0}")
        PART_PROTECTED+=("$is_prot")
        PART_IS_EFI+=("$is_efi")

        printf "  %b[%2d]%b %-16s %10s  %-8s %-16s %b\n" \
            "$C_GOLD" "$idx" "$C_RST" \
            "$path" "$(ib_format_size_human "${size:-0}")" \
            "${fstype:-raw}" "${label:---}" "$tag"
    done < <(lsblk -P -b -o PATH,SIZE,TYPE,FSTYPE,PARTTYPE,PARTTYPENAME,LABEL,MOUNTPOINT 2>/dev/null || true)

    if (( ${#PART_PATHS[@]} == 0 )); then
        ib_warn "No partitions found! Create a free Linux partition (>= ${min_gib} GiB) first, or choose Full disk install."
        return 1
    fi

    echo ""
    # Step A: Select existing Linux root partition
    while true; do
        local rchoice=""
        read -r -p "Select Linux ROOT partition number [1-${#PART_PATHS[@]}] (or 'q' to cancel): " rchoice
        rchoice="${rchoice//[[:space:]]/}"
        [[ "$rchoice" == "q" || "$rchoice" == "Q" ]] && ib_die "Installation cancelled by user."

        if [[ ! "$rchoice" =~ ^[0-9]+$ ]] || (( rchoice < 1 || rchoice > ${#PART_PATHS[@]} )); then
            ib_warn "Please enter a valid number between 1 and ${#PART_PATHS[@]}."
            continue
        fi

        local ridx=$((rchoice - 1))
        local rpath="${PART_PATHS[$ridx]}"
        local rsize="${PART_SIZES[$ridx]}"
        local rprot="${PART_PROTECTED[$ridx]}"
        local refi="${PART_IS_EFI[$ridx]}"

        if [[ "$rprot" == "1" ]]; then
            ib_warn "BLOCKED: '$rpath' is [WINDOWS — PROTECTED]! Refusing to select Windows partition as root."
            continue
        fi
        if [[ "$refi" == "1" ]]; then
            ib_warn "BLOCKED: '$rpath' is an EFI System Partition! Select your Linux partition for root, then pick EFI next."
            continue
        fi
        if (( rsize < min_bytes )); then
            ib_warn "TOO SMALL: '$rpath' is only $(ib_format_bytes_gib "$rsize"), need >= ${min_gib}.0 GiB for profiles '$profiles'."
            continue
        fi

        IB_SELECTED_ROOT="$rpath"
        ib_ok "Selected root partition: $IB_SELECTED_ROOT ($(ib_format_bytes_gib "$rsize"))"
        break
    done

    # Step B: Auto-detect or select existing FAT32 EFI partition (NEVER formatted!)
    echo ""
    if (( ${#EFI_CANDIDATES[@]} == 1 )); then
        local auto_efi="${EFI_CANDIDATES[0]}"
        ib_info "Auto-detected FAT32 EFI partition: $auto_efi (will NOT be formatted)"
        read -r -p "Use $auto_efi as EFI partition? [Y/n]: " use_auto
        if [[ -z "$use_auto" || "$use_auto" =~ ^[Yy]$ ]]; then
            IB_SELECTED_EFI="$auto_efi"
            ib_check_efi_partition "$IB_SELECTED_EFI"
            return 0
        fi
    elif (( ${#EFI_CANDIDATES[@]} > 1 )); then
        ib_info "Detected ${#EFI_CANDIDATES[@]} FAT32 EFI partitions: ${EFI_CANDIDATES[*]}"
    fi

    while true; do
        local echoice=""
        read -r -p "Select FAT32 EFI partition number [1-${#PART_PATHS[@]}] (or 'q' to cancel): " echoice
        echoice="${echoice//[[:space:]]/}"
        [[ "$echoice" == "q" || "$echoice" == "Q" ]] && ib_die "Installation cancelled by user."

        if [[ ! "$echoice" =~ ^[0-9]+$ ]] || (( echoice < 1 || echoice > ${#PART_PATHS[@]} )); then
            ib_warn "Please enter a valid number between 1 and ${#PART_PATHS[@]}."
            continue
        fi

        local eidx=$((echoice - 1))
        local epath="${PART_PATHS[$eidx]}"
        if [[ "$epath" == "$IB_SELECTED_ROOT" ]]; then
            ib_warn "EFI partition must be different from root partition '$IB_SELECTED_ROOT'."
            continue
        fi

        local efs
        efs="$(ib_detect_fstype "$epath")"
        if [[ "$efs" != "vfat" ]]; then
            ib_warn "'$epath' is '${efs:-unformatted}', not FAT32 (vfat). Pick a FAT32 EFI partition."
            continue
        fi

        IB_SELECTED_EFI="$epath"
        ib_check_efi_partition "$IB_SELECTED_EFI"
        return 0
    done
}

# =============================================================================
# Optional Extra Data Drives / HDDs (e.g. D: Install, E: Games -> nofail fstab)
# =============================================================================

# Appends a safe UUID-based nofail entry to target /mnt/etc/fstab
ib_append_extra_fstab_entry() {
    local target_root="$1"
    local part="$2"
    local mountpoint="$3"

    [[ -b "$part" ]] || ib_die "Extra mount device '$part' is not a valid block device."
    [[ "$mountpoint" == /* && "$mountpoint" != "/" && "$mountpoint" != "/boot"* ]] \
        || ib_die "Invalid extra mountpoint '$mountpoint' (use e.g. /mnt/Games)."

    local uuid fstype opts
    uuid="$(blkid -o value -s UUID "$part" 2>/dev/null | head -n1 || true)"
    fstype="$(ib_detect_fstype "$part")"
    [[ -n "$uuid" ]]   || ib_die "Could not read UUID of '$part'."
    [[ -n "$fstype" ]] || ib_die "Could not detect filesystem type of '$part'."

    case "$fstype" in
        ntfs|ntfs3)
            fstype="ntfs3"
            opts="uid=1000,gid=1000,dmask=022,fmask=133,nofail,x-systemd.device-timeout=5s"
            ;;
        vfat|exfat)
            opts="uid=1000,gid=1000,umask=022,nofail,x-systemd.device-timeout=5s"
            ;;
        *)
            opts="defaults,nofail,x-systemd.device-timeout=5s"
            ;;
    esac

    mkdir -p "${target_root}${mountpoint}"
    if grep -q "UUID=${uuid}[[:space:]]" "${target_root}/etc/fstab" 2>/dev/null; then
        ib_warn "UUID=${uuid} ($part) already present in fstab; skipping duplicate."
        return 0
    fi

    printf "\n# IbashoOS extra data drive (%s)\nUUID=%s  %s  %s  %s  0 0\n" \
        "$part" "$uuid" "$mountpoint" "$fstype" "$opts" >> "${target_root}/etc/fstab"
    ib_ok "Added safe nofail mount: $part -> $mountpoint ($fstype)"
}

# Interactive extra-drive picker; populates global array IB_EXTRA_MOUNTS ("part:mountpoint")
ib_select_extra_mounts() {
    local exclude_root="${1:-}"
    local exclude_efi="${2:-}"
    local exclude_disk="${3:-}"
    IB_EXTRA_MOUNTS=()

    local -a CAND_PATHS=()
    local -a CAND_LABELS=()
    local -a CAND_FS=()
    local -a CAND_SIZES=()

    local line=""
    while IFS= read -r line; do
        [[ -z "$line" ]] && continue
        local ptype path pkname size fstype parttype parttypename label mountpoint
        ptype="$(ib_lsblk_get "$line" "TYPE")"
        path="$(ib_lsblk_get "$line" "PATH")"
        pkname="$(ib_lsblk_get "$line" "PKNAME")"
        size="$(ib_lsblk_get "$line" "SIZE")"
        fstype="$(ib_detect_fstype "$path" "$(ib_lsblk_get "$line" "FSTYPE")")"
        parttype="$(ib_lsblk_get "$line" "PARTTYPE")"
        parttype="${parttype,,}"
        parttypename="$(ib_lsblk_get "$line" "PARTTYPENAME")"
        label="$(ib_lsblk_get "$line" "LABEL")"
        mountpoint="$(ib_lsblk_get "$line" "MOUNTPOINT")"

        [[ "$ptype" == "part" && -n "$path" && -n "$fstype" ]] || continue
        [[ "$path" == "$exclude_root" || "$path" == "$exclude_efi" ]] && continue
        [[ -n "$exclude_disk" && "/dev/$pkname" == "$exclude_disk" ]] && continue
        [[ "$mountpoint" == /run/archiso* ]] && continue
        ib_is_efi_partition_meta "$fstype" "$parttype" "$parttypename" && continue

        # Skip MSR, WinRE, swap, LiveCD disk
        case "$parttype" in
            e3c9e316-0b5c-4db8-817d-f92df00215ae|\
            de94bba4-06d1-4d40-a16a-bfd50179d6ac)
                continue ;;
        esac
        [[ "$fstype" == "swap" || "$fstype" == "squashfs" || "$fstype" == "iso9660" ]] && continue

        local live_disk
        live_disk="$(ib_live_disk_name)"
        [[ -n "$live_disk" && "$pkname" == "$live_disk" ]] && continue

        CAND_PATHS+=("$path")
        CAND_LABELS+=("$label")
        CAND_FS+=("$fstype")
        CAND_SIZES+=("${size:-0}")
    done < <(lsblk -P -b -o PATH,PKNAME,SIZE,TYPE,FSTYPE,PARTTYPE,PARTTYPENAME,LABEL,MOUNTPOINT 2>/dev/null || true)

    (( ${#CAND_PATHS[@]} > 0 )) || return 0

    echo ""
    read -r -p "Auto-mount any extra data HDDs/partitions (nofail in /etc/fstab)? [y/N]: " want_extra
    [[ "$want_extra" =~ ^[Yy]$ ]] || return 0

    echo ""
    printf "  Available extra partitions:\n"
    local i
    for ((i = 0; i < ${#CAND_PATHS[@]}; i++)); do
        printf "    %b[%d]%b %-16s %10s  %-8s %s\n" \
            "$C_GOLD" "$((i + 1))" "$C_RST" \
            "${CAND_PATHS[$i]}" "$(ib_format_size_human "${CAND_SIZES[$i]}")" \
            "${CAND_FS[$i]}" "${CAND_LABELS[$i]:-(no label)}"
    done
    echo ""
    read -r -p "Enter numbers separated by spaces (e.g. '1 2', or empty to skip): " sel_line
    [[ -n "${sel_line//[[:space:]]/}" ]] || return 0

    local tok
    for tok in ${sel_line//,/ }; do
        if [[ ! "$tok" =~ ^[0-9]+$ ]] || (( tok < 1 || tok > ${#CAND_PATHS[@]} )); then
            ib_warn "Ignoring invalid selection '$tok'."
            continue
        fi
        local idx=$((tok - 1))
        local cpath="${CAND_PATHS[$idx]}"
        local clabel="${CAND_LABELS[$idx]}"
        local clean_label
        clean_label="$(printf "%s" "$clabel" | tr -cd 'A-Za-z0-9_-')"
        [[ -n "$clean_label" ]] || clean_label="data$((idx + 1))"
        local def_mnt="/mnt/${clean_label}"

        local mnt=""
        read -r -p "  Mount point for $cpath [${def_mnt}]: " mnt
        mnt="${mnt:-$def_mnt}"
        if [[ "$mnt" != /* || "$mnt" == "/" || "$mnt" == "/boot"* ]]; then
            ib_warn "Invalid mount point '$mnt'; using '${def_mnt}'."
            mnt="$def_mnt"
        fi
        IB_EXTRA_MOUNTS+=("${cpath}:${mnt}")
        ib_ok "Queued extra mount: $cpath -> $mnt (nofail)"
    done
}
