#!/usr/bin/env bash
set -euo pipefail

# Read, verify, or flash an 8 MiB ASUS P8C WS ROM onto W25Q64BV/CV/FV via ch341a_spi.

if [ "$#" -lt 1 ]; then
  echo "Usage: $0 <rom.bin> [--read]" >&2
  exit 1
fi

ROM="$1"
MODE="${2:-flash}"
CHIP="W25Q64BV/W25Q64CV/W25Q64FV"

if [ "$MODE" = "--read" ]; then
  sudo flashrom -p ch341a_spi -c "$CHIP" -r "$ROM"
  stat -c "Read %s bytes -> %n" "$ROM"
  sha256sum "$ROM"
  exit 0
fi

if [ ! -f "$ROM" ]; then
  echo "ERROR: File not found: $ROM" >&2
  exit 1
fi

SZ="$(wc -c < "$ROM")"
if [ "$SZ" -ne 8388608 ]; then
  echo "ERROR: Expected 8,388,608-byte 8 MiB ROM, got $SZ bytes." >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "[1/3] Inspecting SPI status registers before write..."
sudo python3 "$SCRIPT_DIR/ch341a-w25q64-qe.py" || true

echo "[2/3] Flashing and verifying $ROM via ch341a_spi..."
sudo flashrom -p ch341a_spi -c "$CHIP" -w "$ROM"

echo "[3/3] Post-flash SPI status register check..."
sudo python3 "$SCRIPT_DIR/ch341a-w25q64-qe.py"
echo "Done."
