# ASUS P8C WS — Coreboot + MrChromebox EDK2 + iPXE Firmware

[![Coreboot Stable Release Cycle](https://github.com/SanjayRavindran/asus-p8c-ws-coreboot/actions/workflows/coreboot-release.yml/badge.svg)](https://github.com/SanjayRavindran/asus-p8c-ws-coreboot/actions/workflows/coreboot-release.yml)

Open-source **Coreboot + MrChromebox EDK2 (`UefiPayloadPkg`) + iPXE** firmware port and automated quarterly release pipeline for the **ASUS P8C WS** (`Intel C216 PCH`, `Intel Xeon E3-1200 v2` / Ivy Bridge, `32 GiB` DDR3-1600 ECC/non-ECC, `8 MiB` `Winbond W25Q64BV/CV/FV` SPI flash).

- Deep register/pinmux/VFIO tables & OCMR guide: [`docs/P8C-WS-GPIO-LED-TUNING-VFIO.md`](docs/P8C-WS-GPIO-LED-TUNING-VFIO.md)
- Firmware component & blob SHA-256 inventory: [`BLOBS.md`](BLOBS.md)
- Automated CI/CD release pipeline: [`.github/workflows/coreboot-release.yml`](.github/workflows/coreboot-release.yml)

---

## 1. Verified Hardware & Flash Layout

| Component | Verified Specification |
|---|---|
| **Motherboard** | ASUS P8C WS (`Intel C216` PCH, `LPC 0x1f.0`, `Nuvoton NCT6776F` Super I/O @ `0x2e` / HWM `0x0290`) |
| **CPU** | Intel Xeon E3-1275 V2 (`4C/8T`, `3.50 GHz` base / `3.90 GHz` 1C turbo, `77 W` SKU TDP, Ivy Bridge `0x306a9`) |
| **Memory** | `32 GiB` (`4 × 8 GiB`) Dual-Channel DDR3-1600 (`800 MHz`), ceiling locked to `1600 MT/s` matching stock `3703`, ECC enabled |
| **Display** | Intel HD P4000 IGD (`00:02.0` `[8086:016a]`) initialized natively via `libgfxinit` (`1920×1080` pre-OS framebuffer cleared before EDK2; full OS `i915drmfb` handoff) |
| **SPI Flash** | `Winbond W25Q64BV/W25Q64CV/W25Q64FV` (`8,388,608` bytes), **`QE=0`** (`SR2=0x00`, C216 uses single-SPI only — **never** set Quad Enable on P8C WS) |
| **Onboard I/O & Add-In** | Dual Intel `82574L` GbE, Intel `I226-V` 2.5 GbE add-in, NVIDIA Tesla P4 (`PCIe 3.0 8.0 GT/s x16` verified), `VIA VT6308S` FireWire, `Realtek ALC892` HDA, `C216 AHCI` (6× SATA), `xHCI` USB 3.0 + `2× EHCI`, `COM1` (`0x3f8`), `LPT1` (`0x378`), `PS/2` |

---

## 2. Build Variants & Release Artifacts

Each release builds **two complete, ready-to-flash `8,388,608`-byte (`8 MiB`) SPI images** plus their corresponding BIOS-region slices (`*-bios-region.bin`):

| Variant | Defconfig | IFD & ME Layout | Recommended Use |
|---|---|---|---|
| **`minimal-me`** *(Active / Recommended)* | [`configs/p8c-ws-8mb-minimal-me.defconfig`](configs/p8c-ws-8mb-minimal-me.defconfig) | `96 KiB` minimal ME (`8.1.2.1318`, `FTPR` RSA VALID) + `AltMeDisable=1` + Unlocked IFD (`FLMSTR1=0xffff0000`, `BIOS@0x019000`, `8,286,208` B BIOS slice, `~5.0 MB` free CBFS) | Primary clean build (`minimal-me`). Initial migration from stock `3703` or `mecleaned-compat` requires external SPI (`CH341A`). |
| **`mecleaned-compat`** | [`configs/p8c-ws-8mb-mecleaned-compat.defconfig`](configs/p8c-ws-8mb-mecleaned-compat.defconfig) | `1.5 MiB` `me_cleaner` ME (`8.1.2.1318`, `FTPR` RSA VALID) + `AltMeDisable=1` + Unlocked IFD (`FLMSTR1=0xffff0000`, `BIOS@0x180000`, `6,815,744` B BIOS slice) | Drop-in stock-offset compatibility layout (`BIOS@0x180000`). |

Both images include MrChromebox EDK2 (`UEFIPAYLOAD`), UEFI Shell, CBFS `efi/ipxe.efi` (`HTTPS`, `imgverify`/`imgtrust`), NVMe DXE (`-D NVME_ENABLE=TRUE`), `SMMSTORE` NVRAM, Secure Boot (`Pkcs7VerifyDxe`, `RngDxe`, `Hash2DxeCrypto`), and `CbfsPayloadAssetsDxe`.

> [!WARNING]
> Keep your separate **stock AMI `3703` physical SPI chip** unmodified as an emergency swap/reference backup. Do **not** run `--set-qe` on P8C WS (`W25Q64BV/CV/FV` must remain `QE=0`).

---

## 3. Stock ASUS `3703` BIOS vs Coreboot Comparison

| Feature / Subsystem | Stock ASUS `3703` AMI BIOS | Our Coreboot + MrChromebox EDK2 |
|---|---|---|
| **Intel Management Engine (ME)** | Full active `ME 8.x` (`1.5 MiB`) | Neutralized `96 KiB` minimal ME + `AltMeDisable=1` (or `1.5 MiB` `me_cleaner`) |
| **Memory Support & Ceiling** | DDR3-1600 max, MRC blob | Native open-source `raminit`, DDR3-1600 locked (`4×8 GiB = 32 GiB` verified), `1T`/`2T` toggle, ECC enabled |
| **UEFI Payload & Storage** | Legacy AMI Aptio IV | Modern MrChromebox EDK2, NVMe boot (`-D NVME_ENABLE=TRUE`), `SMMSTORE` NVRAM, Secure Boot |
| **VFIO & PCIe Passthrough** | Basic VT-d, small MMIO window, auto hardware `x16`/`x8+x8` only | VT-d `DMAR-IR`, PEG `ACS`, Above-4G `30 GiB` MMIO, ReBAR up to `16 GiB`, `IGD_VFIO` primary GPU toggle, **Auto `1x16 Gen3` / dual `x8+x8` switching** (`x8/x4/x4` manual-only) + stock `SaInitPeim` IVB Gen3/x16 recipe + `GP85 PERST#` recovery, ASPM OFF |
| **ASUS Q-LEDs & Power LED** | `CPU`/`DRAM`/`VGA`/`BOOT` + S3 `PLED` blink + `ErP Ready` | **Exact stock GPIO port** (`GPIO48/39/38/22`, `GPIO27` blink in S1/S3, `GPIO31` + `LDN 0x16` ErP) |
| **Q-Fan & Sensors** | NCT6776F SmartFan IV `PECI0` | **Exact stock `Balanced` curve** + `Quiet` / `Performance` / `Full Speed` in CFR + [`configs/asus-p8c-ws-sensors.conf`](configs/asus-p8c-ws-sensors.conf) |
| **EPU / CPU Power Limits** | `EpuHwMode` EPB + TDP config | **EPU (`EPB 6/0/15`)**, `C1E`, Turbo toggle, **`PL1`/`PL2`/`Tau` profiles** (`Stock/95W/125W/45W/35W`) |
| **TPU / BCLK OC (`IccOverClocking`)** | ME ICC mailbox (blocked without full ME; Xeon ratios fused locked) | BCLK OC not applicable with neutralized ME; replaced by **`PL1/PL2` power tuning + K-SKU Turbo ratios** (`MSR 0x1ad`, skipped safely on locked Xeons) |
| **MemOK! / Auto-Recovery (`OCMR`)** | `OCMR_PEI`/`DXE` (`PM1_STS` + TCO + WDT) | **Native OCMR + PCH TCO ~24s watchdog**: `4s` power hold, TCO timeout, or `2×` boot fail triggers `GPIO39` 3× blink + `DDR3-1333 2T` + safe defaults + `RW_MRC_CACHE` preservation |
| **BIOS Flashback / CrashFree** | Closed S5 MCU + `FwCapsuleRecoveryPPI` (`P8CWS.CAP`) | **Built-in `UEFI Shell` + `efi/ipxe.efi`** in SPI flash (`DEL` menu) + **Linux [`scripts/p8c-flash-update.sh`](scripts/p8c-flash-update.sh)** (`--mode coreboot\|bios` with auto backup) + external CH341A (`QE=0`) |
| **Diagnostics & Serial** | No live serial BIOS log | Full `115200 8N1` `COM1` serial logs + `1920×1080` `fb_console` hardware/POST screen (auto-cleared before EDK2) + 7-form CFR Setup (`ESC`) |

---

## 4. Reproducible Local Build & Automated Quarterly Release Cadence

### Automated CI/CD Release Cadence
[`.github/workflows/coreboot-release.yml`](.github/workflows/coreboot-release.yml) tracks Coreboot's quarterly stable releases (`YY.03` / `YY.06` / `YY.09` / `YY.12`) inside `coreboot/coreboot-sdk:2026-09-27_97eb3c4d52`:
- **On `push` to `main`** (touching `blobs/**`, `configs/**`, `patches/**`, `scripts/**`, or the workflow): builds and verifies both 8 MiB ROM variants and uploads `asus-p8c-ws-release-assets` as workflow artifacts.
- **On `schedule` (`0 6 1,15 * *`)** or **`workflow_dispatch`**: resolves the latest upstream `YY.MM` tag (or explicit `coreboot_ref` / `release_tag` input), builds and validates both variants, and publishes a GitHub Release (`v<YY.MM>`) unless that release tag already exists.

### Building Locally
Clone upstream Coreboot at the target tag (e.g. `26.09`) with required submodules, then run [`scripts/build_release_roms.sh`](scripts/build_release_roms.sh) (ideally inside `coreboot/coreboot-sdk:2026-09-27_97eb3c4d52`):

```bash
git clone --depth 1 --branch 26.09 https://github.com/coreboot/coreboot.git coreboot
git -C coreboot submodule update --init --checkout --depth 1 \
  3rdparty/intel-microcode 3rdparty/libgfxinit 3rdparty/libhwbase 3rdparty/vboot

RELEASE_TAG=v26.09 COREBOOT_DIR="$PWD/coreboot" OUT_DIR="$PWD/outputs" \
  bash scripts/build_release_roms.sh
```

The build pipeline automatically:
1. Applies [`patches/0001-p8c-ws-coreboot-enhancements.patch`](patches/0001-p8c-ws-coreboot-enhancements.patch) to Coreboot.
2. Clones MrChromebox EDK2 (`f248a68be339831b69a880d9c932a6a3cf3c461a`) and applies [`patches/0002-edk2-p8c-ws-boot-secureboot-cbfs-ipxe.patch`](patches/0002-edk2-p8c-ws-boot-secureboot-cbfs-ipxe.patch).
3. Builds pinned upstream iPXE (`7c39c04a537ce29dccc6f2bae9749d1d371429c1`) via [`scripts/build_ipxe.sh`](scripts/build_ipxe.sh).
4. Builds both `minimal-me` and `mecleaned-compat` variants (clearing stale `build/me.bin` & `build/descriptor.bin` between variants), injects `efi/ipxe.efi` into CBFS, slices `*-bios-region.bin`, verifies `UEFIPAYLOAD.txt` modules, `ifdtool -d`, `me_cleaner -c`, `cbfstool print`, and `.config` symbols, and emits `SHA256SUMS.txt`.

---

## 5. Custom Firmware Architecture & Flashing / Recovery Playbook

### Pre-OS Hotkeys & Framebuffer Console
1. During coreboot POST, `fb_console` displays live hardware telemetry + CBMEM log tail on the `1920×1080` `libgfxinit` framebuffer (`3s` default pause, extended to `5s` with an **amber banner** during MemOK!/OCMR recovery), then clears before EDK2 handoff.
2. **`ESC`** -> Enter **UEFI Setup (CFR)** with 7 configuration/info forms.
3. **`DEL`** -> Enter **EDK2 Boot Manager / Recovery Menu** (`UEFI Shell`, `iPXE Network Boot`, `Boot From File`).

### MemOK! / OCMR Safe-Mode Recovery Behavior
- Triggers automatically on: **4-second power-button override** (`PM1_STS.PRBTNOR_STS`), **PCH TCO 2nd timeout** (`TCO2_STS.SECOND_TO`), or **2 consecutive incomplete POST attempts** tracked in unchecksummed CMOS byte `0x6c` (trigger reason in `0x6d`).
- Actions taken on recovery boot: blinks `DRAM_LED` (`GPIO39`) 3×, bypasses `RW_MRC_CACHE` without overwriting it, trains **DDR3-1333 2T**, forces `IGD` primary display + `Auto` PEG bifurcation + `Stock TDP`/`Stock Turbo`, and resets `CMOS[0x6c]` to `0xa0` once the payload loads.

### Linux In-Band Flashing ([`scripts/p8c-flash-update.sh`](scripts/p8c-flash-update.sh))
```bash
# 1. Recommended routine update (updates COREBOOT, keeps UEFI NVRAM/SMMSTORE & RW_MRC_CACHE):
sudo bash scripts/p8c-flash-update.sh outputs/asus-p8c-ws-coreboot-v26.09-minimal-me-full.rom

# 2. Full BIOS region update (use when FMAP / cmos.layout / SMMSTORE layout changed):
sudo bash scripts/p8c-flash-update.sh --mode bios outputs/asus-p8c-ws-coreboot-v26.09-minimal-me-full.rom

# 3. Backup only or verify only:
sudo bash scripts/p8c-flash-update.sh --backup-only
sudo bash scripts/p8c-flash-update.sh --verify-only --mode coreboot outputs/asus-p8c-ws-coreboot-v26.09-minimal-me-full.rom
```

### External CH341A SPI Recovery (`W25Q64BV/CV/FV`, `QE=0`)
```bash
# Read twice and verify identical SHA-256 before flashing:
sudo flashrom -p ch341a_spi -c "W25Q64BV/W25Q64CV/W25Q64FV" -r dump1.bin
sudo flashrom -p ch341a_spi -c "W25Q64BV/W25Q64CV/W25Q64FV" -r dump2.bin
sha256sum dump1.bin dump2.bin

# Check status registers (QE must stay 0 / SR2=0x00 on P8C WS) and flash:
sudo bash scripts/flash-ch341a.sh outputs/asus-p8c-ws-coreboot-v26.09-minimal-me-full.rom
```

### Feature Parity Additions (Cross-Board Sync)
Aligned with the ASRock H61M-S1 PLUS, ASUS Z97-A, and Supermicro X9SCM-F Coreboot ports:
- **EDK2 Boot Menu & Timer Parity**: Added 30s idle-timeout `BdsSetConsoleMode (FALSE)` cleanup to `patches/0002-edk2-p8c-ws-boot-secureboot-cbfs-ipxe.patch`, enabled `CONFIG_EDK2_USE_LAPIC_TIMER=y` + `PcdFSBClock=100000000`, and `CONFIG_EDK2_PS2_SUPPORT=y`.
- **Explicit Security/VMX/Flash Flags**: Explicitly pinned `CONFIG_ENABLE_VMX=y` and `CONFIG_BOOTMEDIA_LOCK_NONE=y` in both `minimal-me` and `mecleaned-compat` defconfigs and verified them in `scripts/build.sh`.
- **Hardware Safety Preserved**: Single-SPI `QE=0` rule (`Winbond W25Q64BV/CV/FV`) and `C216` VFIO/PEG settings remain unchanged.
