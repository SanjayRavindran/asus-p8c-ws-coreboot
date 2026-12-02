#!/usr/bin/env bash
set -euo pipefail

# Build both verified 8 MiB ASUS P8C WS ROM variants (minimal-me and mecleaned-compat)
# with MrChromebox EDK2 + iPXE, export BIOS slices, supporting assets, and SHA256SUMS.txt.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="${ROOT_DIR:-$(cd "$SCRIPT_DIR/.." && pwd)}"
COREBOOT_DIR="${COREBOOT_DIR:-$ROOT_DIR/coreboot}"
OUT_DIR="${OUT_DIR:-$ROOT_DIR/outputs}"
RELEASE_TAG="${RELEASE_TAG:-v26.09}"

mkdir -p "$OUT_DIR"
rm -f "$OUT_DIR"/*.rom "$OUT_DIR"/*.bin "$OUT_DIR"/SHA256SUMS.txt

EDK2_CACHE_FD="$(mktemp /tmp/p8cws-uefipayload.XXXXXX.fd)"
IPXE_OUT_DIR="$(mktemp -d /tmp/p8cws-ipxe.XXXXXX)"
trap 'rm -f "$EDK2_CACHE_FD"; rm -rf "$IPXE_OUT_DIR"' EXIT
rm -f "$EDK2_CACHE_FD"

COREBOOT_DIR="$COREBOOT_DIR" IPXE_OUT_DIR="$IPXE_OUT_DIR" \
  bash "$ROOT_DIR/scripts/build_ipxe.sh"

for VARIANT in minimal-me mecleaned-compat; do
  echo ""
  echo "=================================================================="
  echo " Building ASUS P8C WS variant: $VARIANT ($RELEASE_TAG)"
  echo "=================================================================="
  ROOT_DIR="$ROOT_DIR" \
  COREBOOT_DIR="$COREBOOT_DIR" \
  OUT_DIR="$OUT_DIR" \
  RELEASE_TAG="$RELEASE_TAG" \
  VARIANT_NAME="$VARIANT" \
  DEFCONFIG="$ROOT_DIR/configs/p8c-ws-8mb-${VARIANT}.defconfig" \
  EDK2_CACHE_FD="$EDK2_CACHE_FD" \
  IPXE_EFI_FILE="$IPXE_OUT_DIR/ipxe-full.efi" \
    bash "$ROOT_DIR/scripts/build.sh"
done

cp -f "$ROOT_DIR/configs/p8c-ws-8mb-minimal-me.defconfig" "$OUT_DIR/"
cp -f "$ROOT_DIR/configs/p8c-ws-8mb-mecleaned-compat.defconfig" "$OUT_DIR/"
cp -f "$ROOT_DIR/configs/asus-p8c-ws-sensors.conf" "$OUT_DIR/"
cp -f "$ROOT_DIR/patches/0001-p8c-ws-coreboot-enhancements.patch" "$OUT_DIR/"
cp -f "$ROOT_DIR/patches/0002-edk2-p8c-ws-boot-secureboot-cbfs-ipxe.patch" "$OUT_DIR/"
cp -f "$ROOT_DIR/scripts/p8c-flash-update.sh" "$OUT_DIR/"

FULL_COUNT="$(find "$OUT_DIR" -maxdepth 1 -type f -name '*-full.rom' | wc -l)"
BIOS_COUNT="$(find "$OUT_DIR" -maxdepth 1 -type f -name '*-bios-region.bin' | wc -l)"
if [ "$FULL_COUNT" -ne 2 ] || [ "$BIOS_COUNT" -ne 2 ]; then
  echo "ERROR: Expected 2 *-full.rom and 2 *-bios-region.bin files, found full=$FULL_COUNT bios=$BIOS_COUNT" >&2
  exit 1
fi

(
  cd "$OUT_DIR"
  sha256sum *.rom *.bin *.patch *.defconfig *.conf *.sh > SHA256SUMS.txt
)

echo ""
echo "=== BOTH RELEASE ROM VARIANTS BUILT & VERIFIED ==="
cat "$OUT_DIR/SHA256SUMS.txt"
