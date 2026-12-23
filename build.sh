#!/usr/bin/env bash
# Build the NanoArch live ISO with archiso.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROFILE="$ROOT/profile"
WORKDIR="$ROOT/work"
OUTDIR="$ROOT/out"

HOST_PKGS=(archiso squashfs-tools libisoburn mtools dosfstools grub)

if [ "$(id -u)" -ne 0 ]; then
    echo "build.sh must be run as root because mkarchiso needs root privileges." >&2
    echo "Run: sudo $ROOT/build.sh    (or: pkexec $ROOT/build.sh)" >&2
    exit 1
fi

missing=()
for pkg in "${HOST_PKGS[@]}"; do
    if ! pacman -Q "$pkg" >/dev/null 2>&1; then
        missing+=("$pkg")
    fi
done
if [ "${#missing[@]}" -gt 0 ]; then
    echo "Missing host packages: ${missing[*]}" >&2
    echo "Install them with: sudo pacman -S --needed ${missing[*]}" >&2
    exit 1
fi

for cmd in mkarchiso xorriso mksquashfs grub-mkstandalone grub-mkfont mkfs.fat mcopy; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        echo "Required command not found: $cmd" >&2
        exit 1
    fi
done

# Keep the documentation embedded in the image in sync with the root README.
cp "$ROOT/README.md" "$PROFILE/airootfs/usr/share/doc/nanoarch/README.md"

# Make sure the branding images exist and are current.
if [ ! -f "$PROFILE/grub/nanoarch/background.png" ] || [ ! -f "$PROFILE/syslinux/splash.png" ]; then
    echo "Branding images are missing; running assets/make-images.py..." >&2
    python3 "$ROOT/assets/make-images.py"
fi

mkdir -p "$OUTDIR"
rm -rf "$WORKDIR"

echo "==> Building NanoArch ISO"
echo "    profile : $PROFILE"
echo "    output  : $OUTDIR"

mkarchiso -v -r -w "$WORKDIR" -o "$OUTDIR" "$PROFILE"

ISO="$(find "$OUTDIR" -maxdepth 1 -name 'nanoarch-*.iso' -printf '%T@ %p\n' | sort -n | tail -n 1 | cut -d' ' -f2-)"
if [ -z "$ISO" ] || [ ! -f "$ISO" ]; then
    echo "Build finished but no ISO was found in $OUTDIR" >&2
    exit 1
fi

ln -sfn "$(basename "$ISO")" "$OUTDIR/nanoarch.iso"
(cd "$OUTDIR" && sha256sum "$(basename "$ISO")" > "$(basename "$ISO").sha256")

echo
echo "==> Done: $ISO"
echo "    symlink: $OUTDIR/nanoarch.iso"
echo "    size   : $(du -h "$ISO" | cut -f1)"
echo "    sha256 : $(cut -d' ' -f1 "$OUTDIR/$(basename "$ISO").sha256")"
echo
echo "Next steps:"
echo "  * Write to a USB stick : sudo $ROOT/make-usb.sh /dev/sdX"
echo "  * Test in QEMU         : $ROOT/test-qemu.sh uefi"
