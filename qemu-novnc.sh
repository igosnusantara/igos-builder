#!/usr/bin/env bash
set -euo pipefail

# Konfigurasi default (bisa diubah lewat argumen / env var)
ISO_PATH="${1:-}"
VCPUS="${VCPUS:-2}"
RAM_MB="${RAM_MB:-4096}"
VNC_DISPLAY="${VNC_DISPLAY:-1}"       # :1 = port 5901
VNC_PORT=$((5900 + VNC_DISPLAY))
NOVNC_PORT="${NOVNC_PORT:-6080}"
NOVNC_WEB="${NOVNC_WEB:-/usr/share/novnc}"

if [[ -z "$ISO_PATH" || ! -f "$ISO_PATH" ]]; then
    echo "Penggunaan: $0 /path/ke/file.iso"
    echo "Contoh    : RAM_MB=3072 $0 out/ign26-bayu-live-20261230-0909.iso"
    exit 1
fi

# Deteksi otomatis biner QEMU (Fedora/Debian vs AlmaLinux/RHEL/IGN26)
QEMU_BIN="$(command -v qemu-system-x86_64 || { [[ -x /usr/libexec/qemu-kvm ]] && echo /usr/libexec/qemu-kvm; } || true)"
if [[ -z "$QEMU_BIN" ]]; then
    echo "ERROR: QEMU tidak ditemukan (qemu-system-x86_64 maupun /usr/libexec/qemu-kvm)."
    exit 1
fi

if ! command -v websockify >/dev/null 2>&1; then
    echo "ERROR: Perintah 'websockify' tidak ditemukan."
    echo "Instal dengan: sudo dnf install -y python3-websockify novnc"
    exit 1
fi

if [[ ! -d "$NOVNC_WEB" ]]; then
    echo "ERROR: Direktori noVNC '$NOVNC_WEB' tidak ditemukan."
    echo "Instal dengan: sudo dnf install -y novnc"
    exit 1
fi

QEMU_PID=""
WS_PID=""

cleanup() {
    echo ""
    echo "[Cleanup] Menghentikan proses QEMU dan websockify..."
    if [[ -n "$WS_PID" ]] && kill -0 "$WS_PID" 2>/dev/null; then
        kill "$WS_PID" 2>/dev/null || true
    fi
    if [[ -n "$QEMU_PID" ]] && kill -0 "$QEMU_PID" 2>/dev/null; then
        kill "$QEMU_PID" 2>/dev/null || true
    fi
    wait 2>/dev/null || true
    echo "[Cleanup] Selesai."
}
trap cleanup EXIT INT TERM

echo "[1/2] Menjalankan QEMU ($QEMU_BIN) untuk: $ISO_PATH ($VCPUS vCPU, ${RAM_MB} MB RAM)..."
"$QEMU_BIN" \
    -enable-kvm -cpu host \
    -smp "$VCPUS" -m "$RAM_MB" \
    -cdrom "$ISO_PATH" \
    -boot d \
    -vga std \
    -display none \
    -vnc "127.0.0.1:${VNC_DISPLAY}" &
QEMU_PID=$!

# Beri jeda singkat agar socket VNC siap
sleep 1

echo "[2/2] Menjalankan websockify/noVNC di 127.0.0.1:${NOVNC_PORT}..."
websockify --web="$NOVNC_WEB" "127.0.0.1:${NOVNC_PORT}" "127.0.0.1:${VNC_PORT}" >/dev/null 2>&1 &
WS_PID=$!

sleep 1

URL="http://127.0.0.1:${NOVNC_PORT}/vnc.html?autoconnect=true&resize=scale"
echo "=================================================================="
echo " QEMU + noVNC aktif!"
echo " Buka URL ini di browser Anda:"
echo "   $URL"
echo ""
echo " Tekan Ctrl+C di terminal ini untuk menghentikan & cleanup."
echo "=================================================================="

# Tunggu hingga salah satu proses berhenti atau user menekan Ctrl+C
wait -n "$QEMU_PID" "$WS_PID"
