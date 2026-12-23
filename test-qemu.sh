#!/usr/bin/env bash
# Boot NanoArch in QEMU for testing (UEFI/OVMF or BIOS/SeaBIOS).
#
# Interactive window:
#   ./test-qemu.sh uefi
#   ./test-qemu.sh uefi --usb out/nanoarch-usb.img
#   ./test-qemu.sh bios --usb out/nanoarch-usb.img
#   ./test-qemu.sh uefi --iso out/nanoarch.iso
#
# Headless screenshot (after --timeout seconds):
#   ./test-qemu.sh uefi --usb out/nanoarch-usb.img --headless --timeout 40 --shot out/uefi.png
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MODE=""
MODE_KIND="iso"     # iso | usb
USB_IMAGE=""
ISO="$ROOT/out/nanoarch.iso"
MEM="3072"
CPUS="2"
HEADLESS=0
TIMEOUT=45
SHOT=""
MON_SOCK=""

usage() {
    cat <<EOF
Usage: $_ <bios|uefi> [options]

Options:
  --usb <image>       Boot this raw USB image (created by make-usb.sh --image)
  --iso <file>        Use this ISO with CD-ROM boot (default: $ROOT/out/nanoarch.iso)
  --memory <MiB>      Guest RAM (default: $MEM)
  --cpus <n>          Guest CPUs (default: $CPUS)
  --headless          Do not open a window; take a screenshot and exit
  --timeout <sec>     Seconds to wait before the screenshot (default: $TIMEOUT)
  --shot <file.png>   Screenshot path for --headless (default: out/qemu-<mode>.png)
  -h, --help          Show this help
EOF
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        bios|uefi) MODE="$1"; shift ;;
        --usb) MODE_KIND="usb"; USB_IMAGE="${2:?--usb needs a file}"; shift 2 ;;
        --usb=*) MODE_KIND="usb"; USB_IMAGE="${1#*=}"; shift ;;
        --iso) ISO="${2:?--iso needs a file}"; shift 2 ;;
        --iso=*) ISO="${1#*=}"; shift ;;
        --memory) MEM="${2:?--memory needs a value}"; shift 2 ;;
        --cpus) CPUS="${2:?--cpus needs a value}"; shift 2 ;;
        --headless) HEADLESS=1; shift ;;
        --timeout) TIMEOUT="${2:?--timeout needs a value}"; shift 2 ;;
        --shot) SHOT="${2:?--shot needs a file}"; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown argument: $1" >&2; usage; exit 2 ;;
    esac
done

if [ -z "$MODE" ]; then
    usage
    exit 2
fi

QEMU="$(command -v qemu-system-x86_64 || true)"
if [ -z "$QEMU" ]; then
    echo "qemu-system-x86_64 is not installed (pacman -S qemu-base)" >&2
    exit 1
fi

ACCEL=()
if [ -r /dev/kvm ] && [ -w /dev/kvm ]; then
    ACCEL=(-enable-kvm -cpu host)
else
    echo "Warning: /dev/kvm is not accessible, using slow TCG emulation." >&2
    ACCEL=(-accel tcg,thread=multi)
fi

TMPDIR_QEMU="$(mktemp -d "${TMPDIR:-/tmp}/nanoarch-qemu.XXXXXX")"
cleanup() { rm -rf "$TMPDIR_QEMU"; }
trap cleanup EXIT

ARGS=(
    -machine q35
    -m "$MEM"
    -smp "$CPUS"
    -no-reboot
    -vga std
    -nic user,model=e1000
)

if [ "$MODE" = "uefi" ]; then
    OVMF_CODE=""
    OVMF_VARS=""
    for d in /usr/share/edk2/x64 /usr/share/edk2-ovmf/x64 /usr/share/OVMF; do
        if [ -f "$d/OVMF_CODE.4m.fd" ] && [ -f "$d/OVMF_VARS.4m.fd" ]; then
            OVMF_CODE="$d/OVMF_CODE.4m.fd"
            OVMF_VARS="$d/OVMF_VARS.4m.fd"
            break
        elif [ -f "$d/OVMF_CODE.fd" ] && [ -f "$d/OVMF_VARS.fd" ]; then
            OVMF_CODE="$d/OVMF_CODE.fd"
            OVMF_VARS="$d/OVMF_VARS.fd"
            break
        fi
    done
    if [ -z "$OVMF_CODE" ]; then
        echo "OVMF firmware not found (pacman -S edk2-ovmf)" >&2
        exit 1
    fi
    cp "$OVMF_VARS" "$TMPDIR_QEMU/OVMF_VARS.fd"
    ARGS+=(
        -drive "if=pflash,format=raw,readonly=on,file=$OVMF_CODE"
        -drive "if=pflash,format=raw,file=$TMPDIR_QEMU/OVMF_VARS.fd"
    )
fi

if [ "$MODE_KIND" = "usb" ]; then
    if [ ! -f "$USB_IMAGE" ]; then
        echo "USB image not found: $USB_IMAGE" >&2
        echo "Create one with: sudo $ROOT/make-usb.sh --image $USB_IMAGE --size 4G" >&2
        exit 1
    fi
    USB_IMAGE="$(realpath "$USB_IMAGE")"
    ARGS+=(
        -device qemu-xhci
        -drive "id=usbdisk,if=none,format=raw,file=$USB_IMAGE"
        -device usb-storage,drive=usbdisk,bootindex=0
    )
else
    if [ ! -f "$ISO" ]; then
        echo "ISO not found: $ISO (run build.sh first)" >&2
        exit 1
    fi
    ISO="$(realpath "$ISO")"
    ARGS+=(-cdrom "$ISO" -boot order=d)
fi

MON_SOCK="$TMPDIR_QEMU/monitor.sock"
ARGS+=(-monitor "unix:$MON_SOCK,server=on,wait=off")

if [ "$HEADLESS" = 1 ]; then
    [ -n "$SHOT" ] || SHOT="$ROOT/out/qemu-${MODE}-$( [ "$MODE_KIND" = usb ] && echo usb || echo iso ).png"
    mkdir -p "$(dirname "$SHOT")"
    SHOT="$(realpath -m "$SHOT")"
    ARGS+=(-display none)
    "$QEMU" "${ARGS[@]}" "${ACCEL[@]}" &
    QPID=$!
    echo "Booting $MODE ($MODE_KIND) headless for ${TIMEOUT}s (pid $QPID) ..."
    sleep "$TIMEOUT"
    if ! kill -0 "$QPID" 2>/dev/null; then
        echo "QEMU exited unexpectedly." >&2
        wait "$QPID" || true
        exit 1
    fi
    PPM="$TMPDIR_QEMU/shot.ppm"
    if command -v socat >/dev/null 2>&1; then
        ( sleep 0.3; echo "screendump $PPM"; sleep 1.5; echo "quit" ) | socat - "UNIX-CONNECT:$MON_SOCK" >/dev/null 2>&1 || true
    else
        python3 - "$MON_SOCK" "$PPM" <<'PY'
import socket, sys, time
sock, ppm = sys.argv[1], sys.argv[2]
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.connect(sock)
time.sleep(0.3)
s.sendall(f"screendump {ppm}\n".encode())
time.sleep(1.5)
s.sendall(b"quit\n")
time.sleep(0.5)
s.close()
PY
    fi
    for _ in $(seq 1 50); do
        [ -s "$PPM" ] && break
        sleep 0.2
    done
    wait "$QPID" 2>/dev/null || true
    if [ ! -s "$PPM" ]; then
        echo "Failed to take a screenshot (no PPM written)." >&2
        exit 1
    fi
    if command -v ffmpeg >/dev/null 2>&1; then
        ffmpeg -y -loglevel error -i "$PPM" "$SHOT"
    else
        cp "$PPM" "${SHOT%.png}.ppm"
        SHOT="${SHOT%.png}.ppm"
    fi
    echo "Screenshot saved to: $SHOT"
else
    echo "Starting QEMU ($MODE, $MODE_KIND). Close the window or press Ctrl+Alt+G to release the mouse."
    exec "$QEMU" "${ARGS[@]}" "${ACCEL[@]}"
fi
