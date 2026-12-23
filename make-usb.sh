#!/usr/bin/env bash
# Write the NanoArch ISO to a USB stick (or an image file) and add an ext4
# partition labelled NANOARCH_DATA in the remaining free space.
#
# Usage:
#   sudo ./make-usb.sh /dev/sdX                 # write to a real USB stick
#   sudo ./make-usb.sh --image out/usb.img --size 4G
#   sudo ./make-usb.sh --yes /dev/sdX
#
# WARNING: this destroys all data on the target device/image.
#
# Background: the archiso hybrid ISO contains an extra GPT partition entry
# ("ISOHybrid1") that overlaps partition 1, which sgdisk/gdisk refuse to edit.
# This script therefore saves the ISO's MBR boot code, writes a clean GPT with
# partition 1 (ISO9660), 2 (EFI system partition) and 3 (NANOARCH_DATA), and
# then restores a hybrid MBR with the original boot code and entries plus the
# new data partition, so both BIOS (syslinux) and UEFI (GRUB) still boot.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ISO="$ROOT/out/nanoarch.iso"
IMAGE_MODE=0
SIZE=""
ASSUME_YES=0
TARGET=""

usage() {
    cat <<EOF
Usage: $_ [options] <device|image>

Modes:
  <device>                         Write to a block device (e.g. /dev/sdb)
  --image <file>                   Create/use a raw disk image instead
  --size <size>                    Size for a newly created image (e.g. 4G, 8G)
  --iso <file>                     Use another ISO (default: $ROOT/out/nanoarch.iso)
  -y, --yes                        Do not ask for confirmation
  -h, --help                       Show this help

The script writes the hybrid ISO with dd and then appends a third GPT partition
labelled NANOARCH_DATA (ext4) in the remaining space on the stick/image.
The device is rewritten as a clean GPT disk with a BIOS/UEFI hybrid MBR.
EOF
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --image) IMAGE_MODE=1; TARGET="${2:?--image needs a path}"; shift 2 ;;
        --image=*) IMAGE_MODE=1; TARGET="${1#*=}"; shift ;;
        --size) SIZE="${2:?--size needs a value}"; shift 2 ;;
        --size=*) SIZE="${1#*=}"; shift ;;
        --iso) ISO="${2:?--iso needs a path}"; shift 2 ;;
        --iso=*) ISO="${1#*=}"; shift ;;
        -y|--yes) ASSUME_YES=1; shift ;;
        -h|--help) usage; exit 0 ;;
        --) shift; TARGET="${1:-}"; [ "$#" -gt 0 ] && shift ;;
        -*) echo "Unknown option: $1" >&2; usage; exit 2 ;;
        *) [ -z "$TARGET" ] || { echo "Only one target allowed" >&2; exit 2; }; TARGET="$1"; shift ;;
    esac
done

if [ -z "$TARGET" ]; then
    usage
    exit 2
fi

if [ "$(id -u)" -ne 0 ]; then
    echo "make-usb.sh must be run as root (needs dd, sgdisk, mkfs.ext4, losetup)." >&2
    echo "Run: sudo $ROOT/make-usb.sh $*" >&2
    exit 1
fi

for pkg in gptfdisk e2fsprogs util-linux coreutils; do
    if ! pacman -Q "$pkg" >/dev/null 2>&1; then
        echo "Missing host package: $pkg (install with: sudo pacman -S $pkg)" >&2
        exit 1
    fi
done
for cmd in sgdisk mkfs.ext4 losetup blockdev dd wipefs partx sfdisk; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        echo "Required command not found: $cmd" >&2
        exit 1
    fi
done

if [ ! -f "$ISO" ]; then
    echo "ISO not found: $ISO (run build.sh first)" >&2
    exit 1
fi
ISO="$(realpath "$ISO")"
ISO_SIZE="$(stat -c %s "$ISO")"

TMPDIR_USB="$(mktemp -d "${TMPDIR:-/tmp}/nanoarch-usb.XXXXXX")"
cleanup_tmp() { rm -rf "$TMPDIR_USB"; }
trap cleanup_tmp EXIT

part3_node() {
    local dev="$1"
    if [[ "$dev" =~ [0-9]$ ]]; then
        echo "${dev}p3"
    else
        echo "${dev}3"
    fi
}

reread_table() {
    local dev="$1"
    partx -u "$dev" >/dev/null 2>&1 || blockdev --rereadpt "$dev" >/dev/null 2>&1 || true
    if command -v udevadm >/dev/null 2>&1; then
        udevadm settle || true
    fi
}

# Encode a 32-bit unsigned value as 4 little-endian bytes on stdout.
le32() {
    local v="$1"
    printf '%b' "$(printf '\\x%02x\\x%02x\\x%02x\\x%02x' \
        $(( v        & 255 )) \
        $(( (v >> 8) & 255 )) \
        $(( (v >> 16) & 255 )) \
        $(( (v >> 24) & 255 )))"
}

if [ "$IMAGE_MODE" = 1 ]; then
    TARGET="$(realpath -m "$TARGET")"
    mkdir -p "$(dirname "$TARGET")"
    if [ ! -e "$TARGET" ]; then
        if [ -z "$SIZE" ]; then
            echo "Image '$TARGET' does not exist: pass --size (e.g. --size 4G) to create it." >&2
            exit 1
        fi
        truncate -s "$SIZE" "$TARGET"
    fi
    SECTOR_SIZE=512
else
    if [ ! -b "$TARGET" ]; then
        echo "Not a block device: $TARGET (use --image for an image file)" >&2
        exit 1
    fi
    TARGET="$(realpath "$TARGET")"
    SECTOR_SIZE="$(blockdev --getss "$TARGET" 2>/dev/null || echo 512)"
    if [ "$SECTOR_SIZE" != 512 ]; then
        echo "Target logical sector size is $SECTOR_SIZE bytes; the archiso hybrid image requires 512." >&2
        exit 1
    fi
fi

TARGET_SIZE="$(blockdev --getsize64 "$TARGET" 2>/dev/null || stat -c %s "$TARGET")"
if [ "$TARGET_SIZE" -le "$ISO_SIZE" ]; then
    echo "Target ($TARGET_SIZE bytes) is not larger than the ISO ($ISO_SIZE bytes)." >&2
    exit 1
fi
if [ $(( ISO_SIZE % 512 )) -ne 0 ] || [ $(( TARGET_SIZE % 512 )) -ne 0 ]; then
    echo "ISO and target sizes must be multiples of 512 bytes." >&2
    exit 1
fi
ISO_SECTORS=$(( ISO_SIZE / 512 ))
TARGET_SECTORS=$(( TARGET_SIZE / 512 ))

# Unmount any mounted partitions of the target device.
if [ "$IMAGE_MODE" = 0 ]; then
    while read -r part mnt; do
        [ -z "$mnt" ] && continue
        if [ "$part" = "$TARGET" ]; then
            echo "Target device itself is mounted at $mnt; unmount it first." >&2
            exit 1
        fi
        echo "Unmounting $part ($mnt)..."
        umount "$part" || { echo "Failed to unmount $part" >&2; exit 1; }
    done < <(lsblk -lnpo NAME,MOUNTPOINT "$TARGET")
fi

FREE_MIB=$(( (TARGET_SIZE - ISO_SIZE) / 1024 / 1024 ))
if [ "$FREE_MIB" -lt 256 ]; then
    echo "Only ${FREE_MIB} MiB free after the ISO; at least 256 MiB is needed for NANOARCH_DATA." >&2
    exit 1
fi

echo
echo "Target : $TARGET ($(numfmt --to=iec "$TARGET_SIZE"))"
echo "ISO    : $ISO ($(numfmt --to=iec "$ISO_SIZE"))"
echo "Data   : NANOARCH_DATA (ext4) will use the remaining ~${FREE_MIB} MiB"
if [ "$ASSUME_YES" != 1 ]; then
    read -r -p "ALL DATA on $TARGET will be destroyed. Type YES to continue: " reply
    if [ "$reply" != "YES" ]; then
        echo "Aborted."
        exit 1
    fi
fi

echo "==> Wiping old signatures"
wipefs -a "$TARGET" >/dev/null 2>&1 || true

echo "==> Writing hybrid ISO to $TARGET"
# conv=notrunc is essential when TARGET is an image file, otherwise dd would
# truncate it to the ISO size.
dd if="$ISO" of="$TARGET" bs=4M conv=fsync,notrunc status=progress
sync

# Read partition geometry from the ISO's hybrid MBR:
#   partition 1 = ISO9660 filesystem (starting at sector 64)
#   partition 2 = appended EFI system partition (FAT, holds GRUB)
read -r P1_START P1_SIZE ESP_START ESP_SIZE < <(
    sfdisk -d "$TARGET" | awk '
        /start=/ {
            line = $0
            sub(/.*start= */, "", line); split(line, a, ","); start = a[1] + 0
            sub(/.*size= */, "", line);  split(line, a, ","); size  = a[1] + 0
            print start, size
        }' | paste -sd' ' -
)
if [ -z "${ESP_SIZE:-}" ]; then
    echo "Could not find the ISO and EFI partitions in the hybrid MBR of $ISO." >&2
    echo "The ISO must be built with both bios.syslinux and uefi.grub bootmodes." >&2
    exit 1
fi
P1_END=$(( P1_START + P1_SIZE - 1 ))
ESP_END=$(( ESP_START + ESP_SIZE - 1 ))
if [ "$P1_START" != 64 ]; then
    echo "Unexpected ISO partition start ($P1_START); expected 64." >&2
    exit 1
fi
if [ $(( ESP_END + 1 )) -gt "$ISO_SECTORS" ]; then
    echo "EFI partition lies outside the ISO ($ESP_END >= $ISO_SECTORS)." >&2
    exit 1
fi

# Place NANOARCH_DATA right after the ISO's EFI partition, aligned to 1 MiB.
DATA_START=$(( ESP_END + 1 ))
if [ $(( DATA_START % 2048 )) -ne 0 ]; then
    DATA_START=$(( (DATA_START / 2048 + 1) * 2048 ))
fi
LAST_USABLE=$(( TARGET_SECTORS - 34 ))
if [ "$DATA_START" -ge "$LAST_USABLE" ]; then
    echo "Not enough space after the ISO for NANOARCH_DATA." >&2
    exit 1
fi
DATA_SIZE=$(( LAST_USABLE - DATA_START + 1 ))
if [ "$DATA_SIZE" -lt $(( 256 * 2048 )) ]; then
    echo "NANOARCH_DATA would be smaller than 256 MiB." >&2
    exit 1
fi
if [ "$DATA_SIZE" -gt 4294967295 ] || [ "$DATA_START" -gt 4294967295 ]; then
    echo "Warning: target exceeds the 32-bit LBA limit of the hybrid MBR; BIOS may not see partition 3." >&2
fi

# Save the ISO's MBR (bootstrap code + disk signature + first two entries).
MBR_ORIG="$TMPDIR_USB/mbr.orig"
MBR_NEW="$TMPDIR_USB/mbr.new"
dd if="$TARGET" of="$MBR_ORIG" bs=512 count=1 status=none

echo "==> Writing a clean GPT (ISO + EFI + NANOARCH_DATA)"
# Clear the ISO's overlapping GPT/MBR before letting sgdisk create a fresh GPT.
dd if=/dev/zero of="$TARGET" bs=512 seek=0 count=34 conv=notrunc status=none
dd if=/dev/zero of="$TARGET" bs=512 seek=$(( TARGET_SECTORS - 33 )) count=33 conv=notrunc status=none
# -a 1 prevents sgdisk from moving the ISO partition start (64) to 2048;
# Linux and the initramfs find the ISO filesystem by its label/UUID instead.
sgdisk -a 1 \
    -n "1:${P1_START}:${P1_END}" -t 1:0700 -c 1:ISOHybrid \
    -n "2:${ESP_START}:${ESP_END}" -t 2:ef00 -c 2:NanoArchESP \
    -n "3:${DATA_START}:0" -t 3:8300 -c 3:NANOARCH_DATA \
    "$TARGET" >/dev/null

echo "==> Restoring the BIOS/UEFI hybrid MBR"
# Layout: original boot code (0..445), original entries 1-2 (446..477),
# new entry 3 for NANOARCH_DATA (type 0x83), empty entry 4, boot signature.
{
    dd if="$MBR_ORIG" bs=446 count=1 status=none
    dd if="$MBR_ORIG" bs=1 skip=446 count=32 status=none
    printf '\x00\xfe\xff\xff\x83\xfe\xff\xff'
    le32 "$DATA_START"
    le32 "$DATA_SIZE"
    printf '\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00'
    printf '\x55\xaa'
} > "$MBR_NEW"
dd if="$MBR_NEW" of="$TARGET" bs=512 count=1 conv=notrunc status=none
sync

echo "==> Formatting partition 3 as ext4 (NANOARCH_DATA)"
if [ "$IMAGE_MODE" = 1 ]; then
    LOOPDEV="$(losetup --find --show --partscan "$TARGET")"
    cleanup_loop() { losetup -d "$LOOPDEV" 2>/dev/null || true; }
    trap 'cleanup_loop; cleanup_tmp' EXIT
    if command -v udevadm >/dev/null 2>&1; then
        udevadm settle || true
    fi
    partx -u "$LOOPDEV" >/dev/null 2>&1 || true
    expected_bytes=$(( DATA_SIZE * 512 ))
    for _ in $(seq 1 100); do
        if [ -b "${LOOPDEV}p3" ]; then
            actual_bytes="$(blockdev --getsize64 "${LOOPDEV}p3" 2>/dev/null || true)"
            [ "$actual_bytes" = "$expected_bytes" ] && break
        fi
        sleep 0.1
    done
    if [ ! -b "${LOOPDEV}p3" ]; then
        echo "Partition ${LOOPDEV}p3 did not appear" >&2
        exit 1
    fi
    if [ "${actual_bytes:-}" != "$expected_bytes" ]; then
        echo "Partition ${LOOPDEV}p3 has unexpected size (${actual_bytes:-unknown}, expected $expected_bytes)" >&2
        exit 1
    fi
    mkfs.ext4 -F -q -m 0 -L NANOARCH_DATA "${LOOPDEV}p3"
    sync
    losetup -d "$LOOPDEV"
    trap cleanup_tmp EXIT
else
    reread_table "$TARGET"
    PART3="$(part3_node "$TARGET")"
    if [ ! -b "$PART3" ]; then
        reread_table "$TARGET"
    fi
    for _ in $(seq 1 50); do
        [ -b "$PART3" ] && break
        sleep 0.1
    done
    if [ ! -b "$PART3" ]; then
        echo "Partition $PART3 did not appear" >&2
        exit 1
    fi
    mkfs.ext4 -F -q -m 0 -L NANOARCH_DATA "$PART3"
    sync
fi

if [ "$IMAGE_MODE" = 1 ]; then
    # Keep the image writable for the invoking user so QEMU can be run unprivileged.
    owner_uid="${SUDO_UID:-${PKEXEC_UID:-}}"
    if [ -n "$owner_uid" ]; then
        owner_gid="${SUDO_GID:-$(id -gn "$owner_uid" 2>/dev/null || echo "$owner_uid")}"
        chown "$owner_uid:$owner_gid" "$TARGET" 2>/dev/null || true
    fi
fi

echo
echo "==> Partition table of $TARGET (hybrid MBR view; GPT has the same layout):"
sfdisk -l "$TARGET"
echo
echo "==> Done. The USB stick is ready."
echo "    * Boot it on a real machine (UEFI or BIOS), or test with QEMU:"
if [ "$IMAGE_MODE" = 1 ]; then
    echo "        $ROOT/test-qemu.sh uefi --usb $TARGET"
fi
