#!/usr/bin/env bash
set -euo pipefail

# Portable reproducible build & verification script for ASUS P8C WS Coreboot + EDK2 + iPXE.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="${ROOT_DIR:-$(cd "$SCRIPT_DIR/.." && pwd)}"
COREBOOT_DIR="${COREBOOT_DIR:-$ROOT_DIR/coreboot}"
VARIANT_NAME="${VARIANT_NAME:-minimal-me}"
DEFCONFIG="${DEFCONFIG:-$ROOT_DIR/configs/p8c-ws-8mb-${VARIANT_NAME}.defconfig}"
OUT_DIR="${OUT_DIR:-$ROOT_DIR/outputs}"
RELEASE_TAG="${RELEASE_TAG:-v26.09}"
EDK2_CACHE_FD="${EDK2_CACHE_FD:-}"
IPXE_EFI_FILE="${IPXE_EFI_FILE:-}"

case "$VARIANT_NAME" in
  minimal-me)
    BIOS_OFFSET="0x019000"
    EXPECTED_BIOS_SIZE="8286208"
    EXPECTED_FLREG1="FLREG1:    0x07ff0019"
    EXPECTED_FLREG2="FLREG2:    0x00180001"
    ;;
  mecleaned-compat)
    BIOS_OFFSET="0x180000"
    EXPECTED_BIOS_SIZE="6815744"
    EXPECTED_FLREG1="FLREG1:    0x07ff0180"
    EXPECTED_FLREG2="FLREG2:    0x017f0001"
    ;;
  *)
    echo "ERROR: Unsupported VARIANT_NAME='$VARIANT_NAME' (expected minimal-me or mecleaned-compat)" >&2
    exit 1
    ;;
esac

if [ -d /opt/xgcc/bin ]; then
  export PATH="/opt/xgcc/bin:$PATH"
fi

if [ ! -d "$COREBOOT_DIR/src/mainboard/asus/p8x7x-series/variants/p8c_ws" ]; then
  echo "ERROR: COREBOOT_DIR='$COREBOOT_DIR' is not a valid coreboot checkout with asus/p8c_ws." >&2
  exit 1
fi
if [ ! -f "$DEFCONFIG" ]; then
  echo "ERROR: DEFCONFIG='$DEFCONFIG' not found." >&2
  exit 1
fi

mkdir -p "$OUT_DIR"
pushd "$COREBOOT_DIR" >/dev/null

echo "[1/6] Applying ASUS P8C WS coreboot patch (if not already applied)"
PATCH1="$ROOT_DIR/patches/0001-p8c-ws-coreboot-enhancements.patch"
if git apply --check "$PATCH1" >/dev/null 2>&1; then
  git apply "$PATCH1"
  echo "Applied $(basename "$PATCH1")."
elif git apply --reverse --check "$PATCH1" >/dev/null 2>&1; then
  echo "$(basename "$PATCH1") already applied."
elif git apply --3way --check "$PATCH1" >/dev/null 2>&1; then
  echo "Applying $(basename "$PATCH1") with 3-way merge..."
  git apply --3way "$PATCH1"
else
  echo "ERROR: Failed to apply $(basename "$PATCH1") cleanly on $COREBOOT_DIR" >&2
  exit 1
fi

echo "[2/6] Preparing and patching MrChromebox EDK2 UefiPayloadPkg workspace"
EDK2_DIR="$COREBOOT_DIR/payloads/external/edk2/workspace/mrchromebox"
EDK2_REV="$(sed -n 's/^CONFIG_EDK2_TAG_OR_REV="\([^"]*\)"$/\1/p' "$DEFCONFIG" | head -n 1)"
EDK2_REV="${EDK2_REV:-f248a68be339831b69a880d9c932a6a3cf3c461a}"
if [ ! -d "$EDK2_DIR/.git" ]; then
  mkdir -p "$(dirname "$EDK2_DIR")"
  git clone --recurse-submodules -j5 https://github.com/mrchromebox/edk2 "$EDK2_DIR"
  git -C "$EDK2_DIR" checkout --detach "$EDK2_REV" -f
  git -C "$EDK2_DIR" submodule update --init --checkout --recursive
fi

PATCH2="$ROOT_DIR/patches/0002-edk2-p8c-ws-boot-secureboot-cbfs-ipxe.patch"
if git -C "$EDK2_DIR" apply --check "$PATCH2" >/dev/null 2>&1; then
  git -C "$EDK2_DIR" apply "$PATCH2"
  echo "Applied $(basename "$PATCH2")."
elif git -C "$EDK2_DIR" apply --reverse --check "$PATCH2" >/dev/null 2>&1; then
  echo "$(basename "$PATCH2") already applied."
else
  echo "ERROR: Failed to apply $(basename "$PATCH2") cleanly on $EDK2_DIR" >&2
  exit 1
fi

echo "[3/6] Generating .config from $DEFCONFIG (variant=$VARIANT_NAME)"
sed -e "s|\"blobs/|\"$ROOT_DIR/blobs/|g" "$DEFCONFIG" > .config
sed -i '/^CONFIG_LOCALVERSION=/d' .config
echo "CONFIG_LOCALVERSION=\"-p8c-ws-${RELEASE_TAG}-${VARIANT_NAME}\"" >> .config
make olddefconfig UPDATED_SUBMODULES=1

if [ -n "$EDK2_CACHE_FD" ] && [ -f "$EDK2_CACHE_FD" ] && [ "${FORCE_REBUILD_EDK2:-0}" != "1" ]; then
  mkdir -p build
  cp -f "$EDK2_CACHE_FD" build/UEFIPAYLOAD.fd
  touch build/UEFIPAYLOAD.fd
  echo "Reusing cached EDK2 payload: $EDK2_CACHE_FD"
fi

echo "[4/6] Building Coreboot + EDK2 UefiPayloadPkg ($VARIANT_NAME)"
rm -f build/me.bin build/descriptor.bin build/coreboot.pre build/coreboot.rom build/fmap.fmd build/fmap.fmap build/fmap_config.h
make -j"$(nproc)" UPDATED_SUBMODULES=1

if [ -n "$EDK2_CACHE_FD" ] && [ -f build/UEFIPAYLOAD.fd ] && { [ ! -f "$EDK2_CACHE_FD" ] || [ "${FORCE_REBUILD_EDK2:-0}" = "1" ]; }; then
  mkdir -p "$(dirname "$EDK2_CACHE_FD")"
  cp -f build/UEFIPAYLOAD.fd "$EDK2_CACHE_FD"
  echo "Cached EDK2 payload -> $EDK2_CACHE_FD"
fi

echo "[5/6] Auditing EDK2 modules and injecting iPXE into CBFS"
EDK2_REPORT="$COREBOOT_DIR/payloads/external/edk2/workspace/Build/UefiPayloadPkgX64/UEFIPAYLOAD.txt"
if [ -f "$EDK2_REPORT" ]; then
  echo "=== EDK2 MODULE AUDIT ==="
  for req_mod in \
    CbfsPayloadAssetsDxe \
    NvmExpressDxe \
    SecureBootConfigDxe \
    EnrollDefaultKeys \
    Pkcs7VerifyDxe \
    RngDxe \
    Hash2DxeCrypto \
    DxeImageVerificationLib \
    SecurityStubDxe \
    ResetSystemRuntimeDxe; do
    if ! grep -q "$req_mod" "$EDK2_REPORT"; then
      echo "ERROR: Required EDK2 module '$req_mod' missing from $EDK2_REPORT!" >&2
      exit 1
    fi
  done
  echo "Verified all required CBFS Assets, NVMe, Secure Boot, and Reset modules in UEFIPAYLOAD.txt."
fi

if [ -n "$IPXE_EFI_FILE" ]; then
  if [ ! -r "$IPXE_EFI_FILE" ]; then
    echo "ERROR: IPXE_EFI_FILE='$IPXE_EFI_FILE' is missing or unreadable!" >&2
    exit 1
  fi
  echo "Injecting iPXE EFI ($IPXE_EFI_FILE) into CBFS as efi/ipxe.efi (LZMA)..."
  ./build/cbfstool build/coreboot.rom add -f "$IPXE_EFI_FILE" -n efi/ipxe.efi -t raw -c lzma
  if ! ./build/cbfstool build/coreboot.rom print | grep -q 'efi/ipxe.efi'; then
    echo "ERROR: Failed to verify efi/ipxe.efi in CBFS!" >&2
    exit 1
  fi
fi

echo "[6/6] Exporting 8 MiB ROM + BIOS slice and validating ($VARIANT_NAME)"
BASE_NAME="asus-p8c-ws-coreboot-${RELEASE_TAG}-${VARIANT_NAME}"
OUT_FULL="$OUT_DIR/${BASE_NAME}-full.rom"
OUT_BIOS="$OUT_DIR/${BASE_NAME}-bios-region.bin"
LAYOUT_FILE="$OUT_DIR/cbfs-layout-${VARIANT_NAME}.txt"

cp -f build/coreboot.rom "$OUT_FULL"

python3 - "$OUT_FULL" "$OUT_BIOS" "$BIOS_OFFSET" "$EXPECTED_BIOS_SIZE" <<'PY'
import pathlib, sys

full_path, bios_path, offset_s, expected_bios_s = sys.argv[1:5]
bios_off = int(offset_s, 0)
expected_bios = int(expected_bios_s, 0)

rom = pathlib.Path(full_path).read_bytes()
assert len(rom) == 8388608, f"Expected 8388608 B full ROM, got {len(rom)}"
assert rom[0x10:0x14] == b"\x5a\xa5\xf0\x0f", "Missing Intel IFD signature at 0x10"
assert b"__FMAP__" in rom, "Missing __FMAP__ signature in ROM"

bios = rom[bios_off:]
assert len(bios) == expected_bios, f"Expected {expected_bios} B BIOS slice, got {len(bios)}"
pathlib.Path(bios_path).write_bytes(bios)
print(f"Verified 8 MiB ROM ({len(rom)} B) & exported BIOS region (offset=0x{bios_off:06x}, size={len(bios)} B) -> {bios_path}")
PY

{
  echo "=== CBFS PRINT ($BASE_NAME) ==="
  ./build/cbfstool "$OUT_FULL" print
  echo ""
  echo "=== FMAP LAYOUT ($BASE_NAME) ==="
  ./build/cbfstool "$OUT_FULL" layout -w
} > "$LAYOUT_FILE"
cat "$LAYOUT_FILE"

IFDTOOL="$COREBOOT_DIR/build/util/ifdtool/ifdtool"
if [ ! -x "$IFDTOOL" ]; then
  if [ ! -x "$COREBOOT_DIR/util/ifdtool/ifdtool" ]; then
    make -C "$COREBOOT_DIR/util/ifdtool" -j"$(nproc)"
  fi
  IFDTOOL="$COREBOOT_DIR/util/ifdtool/ifdtool"
fi

IFD_OUT="$("$IFDTOOL" -d "$OUT_FULL")"
echo "$IFD_OUT" | grep -E "FLREG|FLMSTR|FLCOMP|Density|AltMeDisable"
echo "$IFD_OUT" | grep -q "FLMSTR1:   0xffff0000"
echo "$IFD_OUT" | grep -q "FLCOMP     0x09300024"
echo "$IFD_OUT" | grep -q "AltMeDisable bit is set"
echo "$IFD_OUT" | grep -q "$EXPECTED_FLREG1"
echo "$IFD_OUT" | grep -q "$EXPECTED_FLREG2"

ME_OUT="$(python3 "$COREBOOT_DIR/util/me_cleaner/me_cleaner.py" -c "$OUT_FULL")"
echo "$ME_OUT"
echo "$ME_OUT" | grep -q "The AltMeDisable bit is SET"
echo "$ME_OUT" | grep -q "Checking the FTPR RSA signature... VALID"

CBFS_LIST="$(./build/cbfstool "$OUT_FULL" print)"
for entry in \
  cpu_microcode_blob.bin \
  fallback/romstage \
  fallback/ramstage \
  fallback/dsdt.aml \
  vbt.bin \
  cmos_layout.bin \
  fallback/postcar \
  fallback/payload \
  efi/ipxe.efi \
  bootblock; do
  echo "$CBFS_LIST" | grep -q "$entry" || { echo "ERROR: Missing CBFS entry '$entry'" >&2; exit 1; }
done

grep -q "^# CONFIG_PCIEXP_ASPM is not set$" .config
grep -q "^# CONFIG_PCIEXP_L1_SUB_STATE is not set$" .config
grep -q "^# CONFIG_PCIEXP_CLK_PM is not set$" .config
for sym in \
  CONFIG_ALWAYS_ALLOW_ABOVE_4G_ALLOCATION \
  CONFIG_PCIEXP_SUPPORT_RESIZABLE_BARS \
  CONFIG_ENABLE_VMX \
  CONFIG_HIDE_MEI_ON_ERROR \
  CONFIG_RAMINIT_ENABLE_ECC \
  CONFIG_SMMSTORE \
  CONFIG_TPM1 \
  CONFIG_BOOTMEDIA_LOCK_NONE \
  CONFIG_EDK2_HAVE_EFI_SHELL \
  CONFIG_EDK2_SECURE_BOOT_SUPPORT \
  CONFIG_EDK2_SERIAL_SUPPORT \
  CONFIG_EDK2_PS2_SUPPORT \
  CONFIG_EDK2_USE_LAPIC_TIMER; do
  grep -q "^${sym}=y$" .config || { echo "ERROR: Missing ${sym}=y in .config" >&2; exit 1; }
done
echo "Verified .config: ASPM=n, Above4G=y, ReBar=y, VMX=y, HideMEI=y, ECC=y, SMMSTORE=y, TPM1=y, LockNone=y, EFI_Shell=y, SecureBoot=y, Serial=y."

popd >/dev/null
echo "Done: $OUT_FULL"
