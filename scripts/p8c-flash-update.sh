#!/usr/bin/env bash
set -euo pipefail

# Safe firmware backup, verify, and internal flash utility for ASUS P8C WS (coreboot)
# Supports:
#   --mode coreboot   (default) Update FMAP COREBOOT region only (preserves SMMSTORE & RW_MRC_CACHE)
#   --mode bios       Update full IFD bios region (0x19000..0x7fffff on minimal-me, or 0x180000..0x7fffff)
#   --backup-only     Read and verify a timestamped full 8 MiB flash backup
#   --verify-only ROM Compare running flash against ROM image without writing
#   --force-board     Bypass DMI baseboard check (use only with verified P8C WS hardware)
#   --yes             Non-interactive confirmation

BACKUP_DIR="/var/backups/p8c-ws-firmware"
MODE="coreboot"
ACTION="flash"
YES=0
FORCE_BOARD=0
CHIP=""
ROM_PATH=""

usage() {
	cat <<'EOF'
Usage:
  sudo p8c-flash-update [options] <rom-image.rom>
  sudo p8c-flash-update --backup-only
  sudo p8c-flash-update --verify-only [--mode coreboot|bios] <rom-image.rom>

Options:
  --mode coreboot   Flash FMAP COREBOOT region only (default; preserves SMMSTORE/NVRAM)
  --mode bios       Flash full IFD bios region (replaces FMAP/COREBOOT/SMMSTORE/RW_MRC_CACHE)
  --backup-only     Read & save a verified 8 MiB flash backup to /var/backups/p8c-ws-firmware/
  --verify-only     Verify running SPI flash matches <rom-image.rom> for selected --mode
  --backup-dir DIR  Override backup directory (default: /var/backups/p8c-ws-firmware)
  --chip NAME       Explicit flashrom -c chip name (auto-selects W25Q64BV/W25Q64CV/W25Q64FV if needed)
  --force-board     Skip DMI "P8C WS" check
  --yes             Do not prompt for interactive confirmation
  -h, --help        Show this help
EOF
}

while [[ $# -gt 0 ]]; do
	case "$1" in
		--mode)
			[[ $# -ge 2 ]] || { echo "ERROR: --mode requires an argument" >&2; exit 2; }
			MODE="$2"
			shift 2
			;;
		--backup-only)
			ACTION="backup"
			shift
			;;
		--verify-only)
			ACTION="verify"
			shift
			;;
		--backup-dir)
			[[ $# -ge 2 ]] || { echo "ERROR: --backup-dir requires a path" >&2; exit 2; }
			BACKUP_DIR="$2"
			shift 2
			;;
		--chip)
			[[ $# -ge 2 ]] || { echo "ERROR: --chip requires an argument" >&2; exit 2; }
			CHIP="$2"
			shift 2
			;;
		--force-board)
			FORCE_BOARD=1
			shift
			;;
		--yes|-y)
			YES=1
			shift
			;;
		-h|--help)
			usage
			exit 0
			;;
		-*)
			echo "ERROR: Unknown option: $1" >&2
			usage >&2
			exit 2
			;;
		*)
			[[ -z "$ROM_PATH" ]] || { echo "ERROR: Unexpected extra argument: $1" >&2; exit 2; }
			ROM_PATH="$1"
			shift
			;;
	esac
done

case "$MODE" in
	coreboot|bios) ;;
	*) echo "ERROR: Invalid --mode '$MODE' (expected coreboot or bios)" >&2; exit 2 ;;
esac

if [[ $EUID -ne 0 ]]; then
	echo "ERROR: Please run as root (e.g., sudo $0 ...)" >&2
	exit 1
fi

command -v flashrom >/dev/null 2>&1 || { echo "ERROR: flashrom not installed" >&2; exit 1; }
command -v python3 >/dev/null 2>&1 || { echo "ERROR: python3 not installed" >&2; exit 1; }

if [[ $FORCE_BOARD -eq 0 ]]; then
	BOARD="$(dmidecode -s baseboard-product-name 2>/dev/null || cat /sys/devices/virtual/dmi/id/board_name 2>/dev/null || true)"
	if [[ "$BOARD" != *"P8C WS"* ]]; then
		echo "ERROR: Baseboard DMI ('$BOARD') does not match 'P8C WS'. Pass --force-board to override." >&2
		exit 1
	fi
fi

mkdir -p "$BACKUP_DIR"
STAMP="$(date +%Y%m%d-%H%M%S)"
BACKUP_FILE="$BACKUP_DIR/p8c-ws-backup-$STAMP.rom"

CHIP_ARGS=()
if [[ -n "$CHIP" ]]; then
	CHIP_ARGS=(-c "$CHIP")
else
	PROBE_OUT="$(flashrom -p internal 2>&1 || true)"
	if grep -q "Multiple flash chip definitions match" <<<"$PROBE_OUT"; then
		if grep -q '"W25Q64BV/W25Q64CV/W25Q64FV"' <<<"$PROBE_OUT"; then
			CHIP="W25Q64BV/W25Q64CV/W25Q64FV"
			CHIP_ARGS=(-c "$CHIP")
			echo "[probe] Auto-selected chip: $CHIP"
		else
			FIRST_CHIP="$(grep -oE '"[^"]+"' <<<"$PROBE_OUT" | grep -v '"Intel C216"' | head -n1 | tr -d '"')"
			if [[ -n "$FIRST_CHIP" ]]; then
				CHIP="$FIRST_CHIP"
				CHIP_ARGS=(-c "$CHIP")
				echo "[probe] Auto-selected chip: $CHIP"
			fi
		fi
	fi
fi

do_backup() {
	echo "[backup] Reading full 8 MiB SPI flash to $BACKUP_FILE ..."
	flashrom -p internal "${CHIP_ARGS[@]}" -r "$BACKUP_FILE"
	sha256sum "$BACKUP_FILE" > "${BACKUP_FILE}.sha256"
	echo "[backup] Saved: $BACKUP_FILE ($(stat -c '%s' "$BACKUP_FILE") bytes)"
	echo "[backup] SHA-256: $(cut -d' ' -f1 "${BACKUP_FILE}.sha256")"
}

if [[ "$ACTION" == "backup" ]]; then
	do_backup
	exit 0
fi

[[ -n "$ROM_PATH" ]] || { echo "ERROR: Missing <rom-image.rom>" >&2; usage >&2; exit 2; }
[[ -f "$ROM_PATH" ]] || { echo "ERROR: File not found: $ROM_PATH" >&2; exit 1; }

ROM_SIZE="$(stat -c '%s' "$ROM_PATH")"
if [[ "$ROM_SIZE" -ne 8388608 ]]; then
	echo "ERROR: Expected 8,388,608-byte ROM for W25Q64, got $ROM_SIZE bytes ($ROM_PATH)" >&2
	exit 1
fi

python3 - "$ROM_PATH" <<'PY'
import sys
data = open(sys.argv[1], "rb").read()
if b"__FMAP__" not in data:
    raise SystemExit("ERROR: Missing __FMAP__ signature in ROM image")
if b"COREBOOT" not in data:
    raise SystemExit("ERROR: Missing COREBOOT region in ROM FMAP")
if data[0x10:0x14] != b"\x5a\xa5\xf0\x0f":
    raise SystemExit("ERROR: Missing Intel IFD signature (0x5aa5f00f) at 0x10")
PY

ROM_DIR="$(dirname "$(readlink -f "$ROM_PATH")")"
ROM_BASE="$(basename "$ROM_PATH")"
if [[ -f "${ROM_PATH}.sha256" ]]; then
	echo "[check] Verifying ${ROM_PATH}.sha256 ..."
	(cd "$ROM_DIR" && sha256sum -c "${ROM_BASE}.sha256")
elif [[ -f "$ROM_DIR/SHA256SUMS.txt" ]] && grep -qE "[ *]${ROM_BASE}$" "$ROM_DIR/SHA256SUMS.txt"; then
	echo "[check] Verifying against $ROM_DIR/SHA256SUMS.txt ..."
	EXPECTED="$(grep -E "[ *]${ROM_BASE}$" "$ROM_DIR/SHA256SUMS.txt" | awk '{print $1}' | head -n1)"
	ACTUAL="$(sha256sum "$ROM_PATH" | awk '{print $1}')"
	if [[ "$EXPECTED" != "$ACTUAL" ]]; then
		echo "ERROR: SHA-256 mismatch! expected=$EXPECTED actual=$ACTUAL" >&2
		exit 1
	fi
	echo "[check] SHA-256 OK: $ACTUAL"
fi

if [[ "$MODE" == "coreboot" ]]; then
	LAYOUT_ARGS=(--fmap -i COREBOOT)
else
	LAYOUT_ARGS=(--ifd -i bios)
fi

if [[ "$ACTION" == "verify" ]]; then
	echo "[verify] Verifying internal SPI region ($MODE) against $ROM_PATH ..."
	flashrom -p internal "${CHIP_ARGS[@]}" "${LAYOUT_ARGS[@]}" -v "$ROM_PATH"
	echo "[verify] MATCHED."
	exit 0
fi

if [[ $YES -eq 0 ]]; then
	echo "About to flash ASUS P8C WS ($MODE mode) with: $ROM_PATH"
	echo "SHA-256: $(sha256sum "$ROM_PATH" | awk '{print $1}')"
	read -r -p "Proceed with backup + flash? [y/N] " reply
	[[ "$reply" =~ ^[Yy]$ ]] || { echo "Aborted."; exit 1; }
fi

do_backup

echo "[flash] Writing & verifying $MODE region via flashrom ..."
flashrom -p internal "${CHIP_ARGS[@]}" "${LAYOUT_ARGS[@]}" --noverify-all -w "$ROM_PATH"
echo "[flash] Complete & verified. Reboot to activate new firmware."

