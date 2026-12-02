# ASUS P8C WS Firmware, Component & Blob Inventory

This document catalogs every open-source firmware component, binary SPI region blob, and hardware configuration used in the ASUS `P8C WS` Coreboot build.

> **Winbond `W25Q64BV/CV/FV` `QE=0` Hardware Notice:** ASUS `P8C WS` (`Intel C216` PCH) uses single-bit SPI (`FLCOMP=0x09300024`, Dual Output Fast Read = `0`, no Quad SPI) and ships with **`QE=0` (`SR2=0x00`)**. Never set Quad Enable (`--set-qe`) on a P8C WS SPI chip.

---

## 1. Open-Source Firmware Components (`COREBOOT` CBFS)

| Component | Version / Commit | Notes |
|---|---|---|
| **Coreboot** | Tracks quarterly `YY.MM` tags (e.g. `26.09`) + [`patches/0001-p8c-ws-coreboot-enhancements.patch`](patches/0001-p8c-ws-coreboot-enhancements.patch) | Native `sandybridge` raminit (`ECC` enabled, DDR3-1600 ceiling), `libgfxinit`, ASUS P8C WS Q-LEDs/Q-Fan/EPU/OCMR/TCO/VFIO tuning |
| **EDK2 `UefiPayloadPkg`** | MrChromebox [`f248a68be339831b69a880d9c932a6a3cf3c461a`](https://github.com/mrchromebox/edk2) + [`patches/0002-edk2-p8c-ws-boot-secureboot-cbfs-ipxe.patch`](patches/0002-edk2-p8c-ws-boot-secureboot-cbfs-ipxe.patch) | `DEL` USB/Boot Menu, `TerminalConIn` pacing, CF9 reset fix, NVMe DXE, Secure Boot (`Pkcs7VerifyDxe`, `RngDxe`, `Hash2DxeCrypto`), unconditional `CbfsPayloadAssetsDxe` for `efi/ipxe.efi` |
| **iPXE** | Upstream [`7c39c04a537ce29dccc6f2bae9749d1d371429c1`](https://github.com/ipxe/ipxe) (`bin-x86_64-efi-sb/ipxe.efi`) | Built from source via [`scripts/build_ipxe.sh`](scripts/build_ipxe.sh) with `HTTPS`, `IMAGE_TRUST_CMD`, `PING_CMD`, `NSLOOKUP_CMD`, `NTP_CMD`, `CERT_CMD`, `#undef CONSOLE_SERIAL`; injected into CBFS as `efi/ipxe.efi` (`LZMA`) |
| **`3rdparty/intel-microcode`** | Bundled from upstream Coreboot tag | Packaged into CBFS `cpu_microcode_blob.bin` for Sandy Bridge / Ivy Bridge Xeon E3-1200 v2 (`0x306a9`) |
| **`3rdparty/libgfxinit` & `libhwbase`** | Bundled from upstream Coreboot tag | Native Intel HD P4000 (`00:02.0`) `1920×1080` pre-OS display & `fb_console` |

---

## 2. Committed Binary Blobs (`blobs/`)

All binary blobs below were extracted from the board's stock ASUS `3703` (`P8C-WS-ASUS-3703.rom`) SPI image (`8,388,608` bytes):

| File | Provenance / Purpose | Size (B) | SHA-256 | Notes |
|---|---|---:|---|---|
| `blobs/descriptor.bin` | Stock ASUS `3703` `FREG0` IFD | `4,096` | `55eccc78a91e1cdba27866ebbf083bb8ca73dfff25aa9e803fbd9cf2d9329d52` | Reference stock locked IFD |
| `blobs/ifd-p8c-ws-minimal-me-unlocked.bin` | Unlocked Minimal-ME IFD (**`minimal-me`**) | `4,096` | `920a8e9aa9eca8d1062972952e841b20ffea660aa3bc2c6bac93e6834b31fa12` | `FLMSTR1/2=0xffff0000`, `FLCOMP=0x09300024`, `FLREG2=0x00180001` (`0x1000..0x18fff`), `FLREG1=0x07ff0019` (`BIOS@0x019000`), `AltMeDisable=1` |
| `blobs/me-p8c-ws-minimal-96k.bin` | Minimal `96 KiB` Intel ME `8.1.2.1318` (**`minimal-me`**) | `98,304` | `8dda1e8360fbb2da05bfcd187f6e7b8a272a67d66bc0074bbfd1410eb35e3e17` | `me_cleaner` truncated `FTPR`, `AltMeDisable` set, `FTPR` RSA signature **VALID** |
| `blobs/ifd-p8c-ws-mecleaned-compat-unlocked.bin` | Unlocked Compat IFD (**`mecleaned-compat`**) | `4,096` | `f24ef715ad7a1c2249cb693563557b5ae6d06f6d3e12516086c49211e26eb5f4` | `FLMSTR1/2=0xffff0000`, `FLCOMP=0x09300024`, `FLREG2=0x017f0001` (`0x1000..0x17ffff`), `FLREG1=0x07ff0180` (`BIOS@0x180000`), `AltMeDisable=1` |
| `blobs/me-p8c-ws-cleaned-compat.bin` | Neutralized `1.5 MiB` Intel ME `8.1.2.1318` (**`mecleaned-compat`**) | `1,568,768` | `fcdae878826ad60d6fbbed8acb76d792b25c3d3d4100ed5076336f3f289300c4` | `me_cleaner -S -d`, `AltMeDisable` set, `FTPR` RSA signature **VALID** |
| `blobs/stock_3703.vbt` | Reference stock ASUS `3703` VBT | `4,280` | `83750200f0dc9ced1c8b76af3d1707964e99a619879a06d7da57405b8f19c287` | Extracted stock `3703` VBT reference (Coreboot builds embed upstream `variants/p8c_ws/data.vbt`) |
| `blobs/ifd_dump.txt` | `ifdtool -d` dump of stock `3703` ROM | `5,881` | `6326c87d0cff362b400e34c2478450447007a875b0c20991108f4890482d2870` | Documents stock `VSCC` (`W25Q64`), `PCHSTRP`, `FLCOMP`, and `FLREG` geometry |

---

## 3. Licenses

- Coreboot components and patches: [`LICENSES/GPL-2.0-only.txt`](LICENSES/GPL-2.0-only.txt) / [`LICENSES/GPL-2.0-or-later.txt`](LICENSES/GPL-2.0-or-later.txt)
- EDK2 `UefiPayloadPkg` & patches: [`LICENSES/BSD-2-Clause-Patent.txt`](LICENSES/BSD-2-Clause-Patent.txt)
- Intel CPU Microcode: [`LICENSES/Intel-Microcode-License.txt`](LICENSES/Intel-Microcode-License.txt)
