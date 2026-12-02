# ASUS P8C WS Coreboot — Stock GPIOs, LEDs, Board Tuning, OCMR Recovery & VFIO Guide

Reference compiled from stock `P8C-WS-ASUS-3703.rom` (`ProjectPEI.efi`, `ProjectDXE.efi`, `ProjectSxSMI.efi`, `ASUS_EUPSxSMI.efi`, `EpuHwModePei.efi`, `EpuHwModeDxe.efi`, `QFanDXE.efi`, `SIOBasicIOPei.efi`, `OCMR_PEI.efi`, `OCMR_DXE.efi`, `IccOverClocking.efi`, `ASUS_USBFLASHBACK.efi`, `FwCapsuleRecoveryPPI.efi`, stock DSDT) and live C216 + NCT6776F + Xeon E3-1275 V2 register verification.

---

## 1. Intel C216 PCH GPIO & ASUS LED Map (`GPIOBASE = 0x0480` Coreboot / `0x0500` Stock)

Static baseline pinmux matches stock BIOS `3703` across Sets 1–3 (`src/mainboard/asus/p8x7x-series/variants/p8c_ws/gpio.c`). Dynamic runtime GPIOs are controlled in `early_init.c`, `board_init.c`, `smihandler.c`, and `acpi/platform.asl`:

| GPIO | Set/Bit | Polarity / Type | Function (Stock `3703` Source) | Coreboot Stage / Runtime Behavior |
|---|---|---|---|---|
| **GPIO22** | Set 1, bit 22 | Active-High Output | `BOOT_DEVICE_LED` (`ProjectDXE`) | Driven HIGH in `BS_POST_DEVICE` when `qled_enable=1`; cleared LOW before payload (`BS_PAYLOAD_LOAD`) |
| **GPIO27** | Set 1, bit 27 | `GPO_BLINK` + Output | Front-Panel `PLED` (`ProjectSxSMI`) | Driven HIGH + `GPO_BLINK[27]=1` on `ACPI_S1`/`S3` when `s3_pled_blink=1`; cleared on `S3` resume & `S4`/`S5` |
| **GPIO31** | Set 1, bit 31 | Output HIGH | `EUP_CTRL` (`ASUS_EUPSxSMI`) | Static HIGH; explicitly asserted HIGH in `ACPI_S4`/`S5` SMM handler when `erp_ready=1` |
| **GPIO38** | Set 2, bit 6 | Active-High Output | `VGA_LED` (`ProjectDXE`) | Driven HIGH during `BS_DEV_INIT` (`libgfxinit`) when `qled_enable=1`; cleared LOW in `BS_POST_DEVICE` |
| **GPIO39** | Set 2, bit 7 | Active-High Output | `DRAM_LED` (`ProjectPEI` / `OCMR`) | Driven HIGH during `romstage` RAM init when `qled_enable=1` (blinks 3× on MemOK!/OCMR safe-mode trigger); cleared LOW in `BS_DEV_INIT` |
| **GPIO48** | Set 2, bit 16 | Active-Low Hi-Z ON | `CPU_LED` (`ProjectPEI`) | Extinguished (driven output LOW) once CPU enters `romstage` and kept LOW |
| **GPIO6, GPIO13** | Set 1 | Inverted Inputs | ACPI wake / GPE inputs (`GP_INV=0x00002040`) | Configured in static `gpio.c` (`GPIO_INVERT`) |
| **GPIO12, 15, 24** | Set 1 | Outputs LOW | Board power/misc control | Configured in static `gpio.c` (`GPIO_LEVEL_LOW`) |
| **GPIO28, 29** | Set 1 | Output LOW / HIGH | Board misc (`GPIO28=LOW`, `GPIO29=HIGH`) | Configured in static `gpio.c` |
| **GPIO32, 33, 72** | Set 2/3 | Outputs | `GPIO32=HIGH`, `GPIO33=HIGH`, `GPIO72=LOW` | Configured in static `gpio.c` |

Live coreboot `GPIOBASE (0x0480)` verification snapshot:
- Set 1: `USE_SEL (+0x00)=0xb943b1c3`, `IO_SEL (+0x04)=0x0ebf6fc3`, `GP_LVL (+0x0c)=0xe8bb6fff`, `GPO_BLINK (+0x18)=0x00000000`, `GP_INV (+0x2c)=0x00002040`
- Set 2: `USE_SEL2 (+0x30)=0x020300c7`, `IO_SEL2 (+0x34)=0x1f56ff34`, `GP_LVL2 (+0x38)=0xbefc7f07`
- Set 3: `USE_SEL3 (+0x40)=0x00000130`, `IO_SEL3 (+0x44)=0x00000ef0`, `GP_LVL3 (+0x48)=0x00000cef`

---

## 2. Nuvoton NCT6776F Super I/O Pinmux, Tuning & Q-Fan (`0x2e`, HWM `0x0290`)

- **Global Pinmux Registers (`early_init.c`)**: `0x1a=0xc8`, `0x1b=0x0e`, `0x1c=0x83`, `0x24=0x20`, `0x27=0x10`, `0x2a=0x68`, `0x2c=0x80`.
- **Logical Devices (`overridetree.cb` / `early_init.c` / `smihandler.c`)**:
  - `LDN 0x01` (`LPT1`): `0x0378`, IRQ `5`, `0xf0=0x3c` (Printer mode, no DMA)
  - `LDN 0x02` (`COM1`): `0x03f8`, IRQ `4` (16550A console & SPCR)
  - `LDN 0x05` (`PS/2 KBC`): `0x0060`, IRQ `1`/`12`, runtime `ps2_port_role` (`Keyboard` / `Mouse` / `Auto`)
  - `LDN 0x09` (`GPIO2..6`): `209` (`0xe0=0xef`), `309` (`0xea=0xff`), `409/509/609` enabled
  - `LDN 0x0a` (`ACPI`): `e0=0x01` (S5 clears bit 6), `e4` (bit 4 set for S3 DRAM power), `e5=0x02`, `e6=0x0c` (S5 sets bit 4), `e7=0x11`, `f1=0xd0`, `f2=0x5d`
  - `LDN 0x0b` (`HWM`, `0x0290`): `e0=0x7f`, `e1=0x7f`, `f3=0xa4`
  - `LDN 0x16` (`Deep Sleep / ErP Ready`): `CR 0x30` bit 0 + `CR 0xe2=0x0a` toggled in `p8c_late_init` and S4/S5 SMI handler
- **SmartFan IV Profiles (`board_init.c`)**: Driven by `PECI0` (`0x0c`), `TjMax = 105 C`:
  - `Balanced` (Default, matches stock `3703`): `CPU_FAN` (Bank 2) `20-80-100-100 C` (`25-85-100-100%`), `CHA_FAN1`/`CHA_FAN2/3` (Banks 1/3) `30-75-75-75 C` (`60-100-100-100%`)
  - `Quiet`, `Performance`, `Full Speed` selectable in UEFI Setup
- **ASUS EPU Power Profile (`model_206ax_init.c`)**: Writes `MSR_POWER_CTL` (`0x1fc`) bit 18 (EPB enable) + bit 1 (`C1E`) and programs package `IA32_ENERGY_PERF_BIAS` (`0x1b0`):
  - `Balanced`: `EPB = 6`
  - `Performance`: `EPB = 0`
  - `Power Saving`: `EPB = 15`
- **CPU Power Limits (`PL1`/`PL2`/`Tau`, `model_206ax_init.c`)**: Programs `MSR_PKG_POWER_LIMIT` (`0x610`) via CFR option `cpu_power_limit` (clamped by `MSR_PKG_POWER_SKU` `0x614` min/max limits):
  - `Stock_TDP` (`0`, Default): SKU TDP (`77 W` PL1 / `96 W` PL2 / `28 s` Tau on Xeon E3-1275 V2; `MSR 0x610=0x0000830200dc8268`)
  - `Sustained_95W` (`1`): `95 W` PL1 / `119 W` PL2 / `56 s`
  - `Workstation_125W` (`2`): `125 W` PL1 / `150 W` PL2 / `56 s`
  - `Eco_45W` (`3`): `45 W` PL1 / `65 W` PL2 / `28 s`
  - `LowPower_35W` (`4`): `35 W` PL1 / `45 W` PL2 / `28 s`
- **Unlocked K-SKU Turbo Ratios (`cpu_turbo_oc`, `model_206ax_init.c`)**:
  - Programs `MSR_TURBO_RATIO_LIMIT` (`0x1ad`) presets (`Stock`, `+2/+4/+6` bins, `40x` all-core, `42x` all-core) **only** when `MSR_PLATFORM_INFO` (`0xce`) bit 28 (`PLATFORM_INFO_SET_TURBO_LIMIT`) is `1`.
  - Locked Xeon CPUs (such as `E3-1275 V2`, where `MSR 0xce = 0x00081010e0012300`, bit 28 = `0`) safely skip the write without faulting; `i5-3570K` / `i7-3770K` CPUs apply the selected bins.

---

## 3. MemOK! / OCMR Auto-Recovery & PCH TCO Watchdog (`ocmr.h`)

Modeled after stock `OCMR_PEI.efi` (which monitors `PM1_STS` & PCH TCO rather than a separate button on P8C WS), combined with `sandybridge/raminit.c` multi-step DRAM retry:

- **CMOS Layout Allocation (`cmos.layout`, `ocmr.h`)**:
  - `CONFIG_CMOS_POST_OFFSET = 0x70` occupies **both dual-bank bytes `0x70..0x72`** (`0x70` magic `0x80`/`0x81`, `0x71` bank 0 code, `0x72` bank 1 code) and optional `0x73..0x7a`.
  - Unchecksummed OCMR scratchpad bytes are placed safely outside `CMOS_POST` and `check_sum` (`0x7b..0x7c`):
    - `0x6c` (bits `864..871`): `ocmr_state` (`0xa0 | (ACTIVE << 2) | fail_count`)
    - `0x6d` (bits `872..879`): `ocmr_reason` (`bit0=TCO`, `bit1=4S_BTN`, `bit2=BOOTLOOP`)
- **Early Detection & PCH TCO Watchdog (`early_init.c`)**:
  - In `mainboard_early_init()` (non-S3 boot), checks `TCO2_STS.SECOND_TO` (`PMBASE+0x66`), `PM1_STS.PRBTNOR_STS` (`PMBASE+0x00`, 4-second power button override), and `fail_count >= 2` (excluding internal `SSKPD_HI` `0xa50` RAM retry resets).
  - Arms C216 PCH TCO hardware watchdog (`TCO_TMR = 20` -> `~24 s = 2 × 20 × 0.6 s`, clears `RCBA GCS[5] NO_REBOOT`, unhalts `TCO1_CNT[11]`).
  - If triggered (`ocmr_enable=1`): sets `OCMR_FLAG_ACTIVE`, blinks `DRAM_LED` (`GPIO39`) 3×, clamps DRAM ceiling to **DDR3-1333 (`TCK_666MHZ`) + 2T (`tCMD=512`)**, bypasses `RW_MRC_CACHE` without overwriting it, and temporarily reverts `primary_display` (IGD), `peg_bifurcation` (Auto), `cpu_power_limit` (Stock), and `cpu_turbo_oc` (Stock) to safe defaults.
- **Clean Disarm & Commit (`board_init.c`, `fb_console.c`)**:
  - `p8c_late_init()` (`BS_POST_DEVICE`, `BS_ON_EXIT`) halts `TCO1_CNT` (`TCO_TMR_HLT=1`), restores `RCBA GCS[5]=1`, and clears TCO status **before** `fb_console` delay and **before** `intel_pch_finalize_smm()` locks `TCO_LOCK` (`TCO1_CNT = 0x1800`).
  - `fb_debug_render()` (`BS_PAYLOAD_LOAD`, `BS_ON_ENTRY`) renders an amber warning banner and enforces `pause >= 5s` when OCMR Safe Mode is active.
  - `p8c_qleds_payload_off()` (`BS_PAYLOAD_LOAD`, `BS_ON_EXIT`) commits a clean boot (`CMOS[0x6c] = 0xa0`), so the subsequent normal reboot automatically returns to full DDR3-1600 using the preserved `RW_MRC_CACHE`.

---

## 4. UEFI Setup (CFR) Menu Reference (`ESC` at Boot)

1. **System & Hardware Information**: Live readout of Board, CPU, Memory totals, per-slot SPD (`DIMM_A1..B2`), IGD/PEG, NICs & FireWire, Add-in Cards, SATA/USB, I/O + VT-d + ME status, Power/OCMR/Recovery summary, and NCT6776F sensors.
2. **VFIO & PCIe Passthrough**:
   - `Intel VT-d (IOMMU / DMAR)` (`vtd_enable`, default `Enable`)
   - `PCIe ACS Isolation (PEG Slots)` (`pcie_acs_enable`, default `Enable` — programs PCIe Ext Cap `0x000d` `SV|TB|RR|CR|UF` on CPU PEG root ports)
   - `Primary Boot Display (VFIO)` (`primary_display`, default `Intel IGD (VFIO Host)` vs `PEG Discrete GPU`)
   - `PCIe x16 Slot Switching` (`peg_bifurcation`: `Auto (1x16 Gen3 / Dual x8+x8)` default, `Force 1x16 Gen3 (Slot 1 Only)`, `Force 2x8 (Slot 1 + Slot 2)`, `Manual 1x8+2x4 (Manual Only)`)
   - Built-in VFIO readiness summary: `Above-4G MMIO (30 GiB)` (`ALWAYS_ALLOW_ABOVE_4G_ALLOCATION`), `Resizable BAR up to 16 GiB` (`PCIEXP_DEFAULT_MAX_RESIZABLE_BAR_BITS=34`), `SR-IOV & Hotplug` enabled, `ASPM` disabled (`PCIEXP_ASPM=n`).
3. **System & CPU Configuration**: `IGD UMA Size`, `DRAM Max Frequency` (capped at `1600 MT/s`), `Force DDR3 2T Command Rate` (`dram_force_2t`), `Hyper-Threading`, `Intel Turbo Boost`, `CPU Power Limit (PL1/PL2)` (`cpu_power_limit`), `Turbo Ratio Limit (K-SKU Only)` (`cpu_turbo_oc`), `CPU Enhanced C1E Halt`, `SATA Mode`, `Non-maskable Interrupts`.
4. **ASUS Board Tuning, LEDs & Cooling**: `ASUS EPU Power Profile (EPB)`, `Q-Fan SmartFan IV Profile`, `ASUS Q-LEDs (CPU/DRAM/VGA/BOOT)`, `S3 Sleep Power LED Blink`, `Monitor Debug/POST Pause`.
5. **Onboard Devices**: `Front Panel Audio Type` (`HD` / `AC97`), `Combo PS/2 Port Role` (`Keyboard` / `Mouse` / `Auto`).
6. **Power Management**: `Restore AC Power Loss`, `Wake-on-LAN (S3/S4/S5)`, `ErP Ready (Deep S4/S5)`.
7. **Recovery, Watchdog & Firmware Flash**:
   - `MemOK! / OCMR Auto-Recovery` (`ocmr_enable`, default `Enable`)
   - `Pre-OS Boot Watchdog (PCH TCO ~24s)` (`ocmr_wdt_enable`, default `Enable`)
   - `Force DDR3 2T Command Rate` (`dram_force_2t`, default `Disable`)
   - Built-in trigger & recovery quick reference (`4s` power hold / `2x` failed POST, `DEL` menu UEFI Shell + iPXE, Linux `p8c-flash-update`, CH341A `QE=0`).

---

## 5. Recovery, In-Band Flashing & Why `CONFIG_VBOOT` Is Omitted

- **Pre-OS Recovery (`DEL` Boot Menu)**: Both **UEFI Shell** (`CONFIG_EDK2_HAVE_EFI_SHELL=y`, compiled inside `UEFIPAYLOAD.fd`) and **iPXE Network Boot** (`efi/ipxe.efi` in CBFS) are stored directly in SPI flash (`minimal-me` still retains `~5.0 MB` free in CBFS).
- **Linux In-Band Flasher (`p8c-flash-update`)**: Installed at `/usr/local/sbin/p8c-flash-update` on the P8C WS host (`scripts/p8c-flash-update.sh`):
  - Auto-selects `W25Q64BV/W25Q64CV/W25Q64FV` when `flashrom` reports multiple matching W25Q64 chips.
  - Verifies board DMI (`P8C WS`), `8,388,608`-byte image size, `__FMAP__` + `COREBOOT` + Intel IFD signature, and SHA-256 (`SHA256SUMS.txt` or `.sha256`), then takes an automatic verified 8 MiB backup in `/var/backups/p8c-ws-firmware/` before flashing and verifying.
  - `--mode coreboot` (default): writes `--fmap -i COREBOOT`, preserving `SMMSTORE` (UEFI NVRAM/Secure Boot keys) and `RW_MRC_CACHE`.
  - `--mode bios`: writes full `--ifd -i bios` (use when `cmos.layout`/FMAP/SMMSTORE layout changes).
- **Why `CONFIG_VBOOT` was NOT forced**: On an 8 MiB flash chip without an onboard TPM (`TPM_MOCK_SECDATA`), splitting `COREBOOT` into `RO` + `RW_A` shrinks free CBFS space, conflicts with `TPM1` header compatibility and single-region `SMMSTORE`/`cmos_layout` updates, while adding unnecessary complexity given CH341A external recovery + `p8c-flash-update` + UEFI Shell + iPXE.

---

## 6. VFIO, GPU Passthrough, vGPU & New NIC Verification

- **DMAR & Interrupt Remapping**: Dual IOMMU units active (`dmar0 = 0xfed90000`, `dmar1 = 0xfed91000`, `DMAR-IR` enabled in cluster `x2apic` mode).
- **IOMMU Groups (With Tesla P4 + Intel I226-V Installed: 15 isolated groups `0..14`)**:
  - `Group 0`: `00:02.0` Intel IGD (`8086:016a`, host display `i915drmfb`)
  - `Group 2`: `00:01.0` PEG Root Port (`8086:0151`, ACS active) + `01:00.0` **NVIDIA Tesla P4** (`10de:1bb3`, **PCIe Gen3 `8.0 GT/s` x16** verified, Above-4G BAR1 `256 MiB` @ `0xfe0000000` + BAR3 `32 MiB` @ `0xff0000000`)
  - `Group 3 / 4 / 9`: `00:14.0` xHCI (`8086:1e31`), `00:1a.0` / `00:1d.0` EHCI USB 2.0
  - `Group 5`: `00:1b.0` HDA Audio (`8086:1e20`)
  - `Group 6 / 7 / 8`: C216 PCH PCIe Root Ports `00:1c.0`, `00:1c.4`, `00:1c.5` (Linux PCH ACS quirk enabled)
  - `Group 10`: `00:1e.0` + `06:03.0` VIA VT6308S FireWire (`1106:3044`)
  - `Group 12`: `03:00.0` **Intel I226-V 2.5 GbE** (`8086:125c`, `igc`, `enp3s0`, `5 GT/s x1`)
  - `Group 13 / 14`: `04:00.0` (`enp4s0`) & `05:00.0` (`enp5s0`) onboard Intel 82574L GbE (`e1000e`)
  - Host PCIe root window: 32-bit `0x82a00000..0xefffffff` and 64-bit Above-4G `0x87d600000..0xfffffffff`.
- **Recommended Kernel Command Line**: Add `intel_iommu=on iommu=pt` for host passthrough performance while preserving DMA isolation for VFIO-assigned devices (`kvm`, `kvm_intel`, `vfio`, `vfio_pci`, `vfio_iommu_type1`, `iommufd`, `mdev` loaded).

### Live Verification Records
1. **Intel `I226-V` 2.5 GbE (`0000:03:00.0` / `enp3s0`, Group 12)**:
   - Native link: `2500Mb/s Full`, zero RX/TX/CRC errors, `0.48 ms` avg ICMP RTT and clean TCP handshakes on `192.168.1.39`.
   - Live VFIO test: unbound `igc`, bound `vfio-pci`, attached `/dev/vfio/12` via `VFIO_TYPE1_IOMMU` (`Region 0 = 1 MiB`, `Region 3 = 16 KiB`), executed `VFIO_DEVICE_RESET` cleanly, and restored `igc` (`enp3s0` back `UP` at `2500Mb/s`).
2. **NVIDIA Tesla P4 Direct GPU Passthrough (`0000:01:00.0`, Group 2)**:
   - Unloaded host `nvidia` stack, bound `01:00.0` to `vfio-pci`, verified `/dev/vfio/2` `VFIO_TYPE1_IOMMU` (`viable=True`, BAR0 `16 MiB`, BAR1 `256 MiB`, BAR3 `32 MiB`, `VFIO_DEVICE_RESET PASS`).
   - Booted diskless QEMU/KVM + OVMF (`q35`, `OVMF_CODE_4M.fd`): QMP `query-pci` enumerated `10de:1bb3` (`3D controller`) inside the guest with BAR0 @ `0x81000000`, BAR1 `256 MiB` Above-4G @ `0x800000000`, and BAR3 `32 MiB` Above-4G @ `0x810000000`, with zero `DMAR`/IOMMU faults.
3. **NVIDIA vGPU (`580.196.09` DKMS + `mdev` + QEMU/OVMF + DLS)**:
   - Rebuilt `/boot/initrd.img-7.0.0-44-generic` (`update-initramfs -u`) to replace a stale `535.309.01` initrd `nvidia.ko.zst` with the active `580.196.09` DKMS module.
   - `nvidia-vgpud` + `nvidia-vgpu-mgr` registered all 12 `GRID P4-*` vGPU profiles (`nvidia-smi` reports `Tesla P4 8192 MiB`, `P8` `10W`, `fastapi-dls` healthy).
   - Created `nvidia-65` (`GRID P4-4Q`, `4096 MiB` VRAM) mediated device and attached it to diskless QEMU/KVM + OVMF: `nvidia-smi` confirmed **`4000MiB`** allocated to `vgpu` (`4033MiB / 8192MiB`), QMP `query-pci` enumerated the mediated vGPU as VGA `10de:1bb3` with Above-4G BAR1/BAR3 (`0x800000000`/`0x810000000`), and clean teardown left zero `DMAR`/`Xid` errors.
   - Operational note: `/home/zero/vms/start_all_vms.sh` attaches VM NICs to bridge `br0`, which is not yet defined in `/etc/netplan/01-netcfg.yaml`.
4. **Pass A — Normal Boot & TCO Watchdog (`bootlog-ocmr-pl-recovery-verify.txt`)**:
   - Serial confirmed `OCMR: PCH TCO boot watchdog armed (~24s timeout)` -> `CPU: Power Limits PL1=77W PL2=96W Tau=28s` -> `OCMR: PCH TCO boot watchdog disarmed cleanly (POST passed)` -> `FB_CONSOLE: rendered 1920x1080 debug log (6295 lines, last_post=0x9c, pause=3s, cleared for payload)`.
   - Live OS confirmed `TCO1_CNT=0x1800` (`TCO_LOCK=1, TCO_TMR_HLT=1`), `TCO2_STS=0x0000`, `CMOS[0x6c]=0xa0`, `MSR 0x610=0x0000830200dc8268`, `32 GiB DDR3-1600`.
5. **Pass B — MemOK!/OCMR Safe-Mode Recovery & Auto-Return (`bootlog-ocmr-safemode-test.txt`)**:
   - Set `CMOS[0x6c]=0xa2` and rebooted; serial confirmed `OCMR: MemOK! safe-mode recovery ACTIVE (reason=0x4: BOOTLOOP)`, `clamping DRAM frequency to DDR3-1333 (666 MHz)`, `cmd_stretch=2` (2T), `skipping MRC cache save (OCMR safe mode)`, `pause=5s`, `DDR3-1332` (`1332 MT/s` in `dmidecode -t 17`), and auto-reset `CMOS[0x6c]=0xa0` on payload launch.
   - Next reboot automatically restored `32 GiB DDR3-1600` (`1600 MT/s`) from preserved `RW_MRC_CACHE`.
6. **Pass C — Non-Destructive Region Verify (`--mode coreboot --verify-only`)**:
   - `sudo /usr/local/sbin/p8c-flash-update --mode coreboot --verify-only ...` matched (`Using region: "COREBOOT". Verifying flash... VERIFIED. [verify] MATCHED.`).
7. **Pass D — Automatic PCIe Switching & IVB `SaInitPeim` 16-Lane Recipe (`bootlog-peg-auto-x16.txt`)**:
   - **Auto Switching (`early_init.c`, `northbridge.c`, `pcie.c`, `cfr.c`, `hw_info.c`)**:
     - Default `peg_bifurcation=0` (`Auto`) reads CPU hardware strap `00:01.0 +0x504[17:16]` (`CFG[6:5]`): `CFG=3` (`11b`, single card in `PCIEX16_1`) enables `PEG10` only (`1x16` Gen3) and disables `PEG11`/`PEG12`; `CFG=2` (`10b`, cards in `PCIEX16_1` + `PCIEX16_2`) enables `PEG10`+`PEG11` (`x8/x8`) and disables `PEG12`.
     - `1x8+2x4` (`PEG12`) is strictly manual opt-in (`peg_bifurcation == 3`) because P8C WS wires Slot 4 (`PCIEX16_3`) to `PEG60` (`00:06.0`) and Slot 6 (`PCIEX16_4`) to PCH RP1, leaving no physical slot on `PEG12`.
   - **Ported Stock `3703` `SaInitPeim.efi` Ivy Bridge PEG Recipe**:
     - `early_init.c` holds `0x250[2]` link training, runs `ivb_peg_dmi_recipe()` across all 8 bundles / 16 lanes (`0x914[31]/[10]`, `0x700`, `0x904`, `0x90c`, `0xa00[21]`, `0xa04[11]`, `0xdd8[14]` Gen3 EQ), sets `0xc38` / `0x258[29]` / `LNKCTL2=Gen3` (`0x3`) on active `00:01.x` (`Gen2` on `00:06.0`), releases `AFE_PWRON[16]` calibration, and releases `0x250[2]`.
     - `pcie.c` (`sa_pcie_scan_bridge()`) verifies downstream capability vs trained width/speed; if a `1x16`-strapped Gen3 `x16` card trains narrower (`<x16`), it executes `peg_retrain_link()` and falls back once to the stock `SaInitPeim.efi` `NCT6776F` `GP85` (`LDN 7 0xe0/0xe1`, mask `0x20`) 10 ms `PERST#` pulse + retrain.
   - **Live Hardware Verification on Tesla P4 (`01:00.0`)**:
     - Serial confirmed `PEG: mode=0 (Auto) strap=CFG[6:5]=3 (1x16) DEVEN=0x00002019`, and all `SaInitPeim` recipe registers are active in Linux (`00:01.0 +0x258=0x60000600`, `+0x914=0x9021a480`, `+0xa00=0x03242010`, `+0xdd8=0xf9404400`, `+0x504=0x00030000`).
     - Exhaustive disassembly of all 60 stock `3703` EFI modules (`SBPEI`, `SIOBasicIOPei/Dxe`, `ProjectPEI/DXE`, `NBPEI/DXE`, `SaInitPeim`) confirmed zero PCH/SIO GPIOs drive `ASM1480 SEL` (tied in hardware to `PCIEX16_2` `PRSNT#` / `CFG[5]`).
     - After physical reseating in `PCIEX16_1`, `00:01.0 +0x214` reports **`0x0007ffff`** (all 16 lanes `0..15` active in `L0`), `LnkSta2` reports **`EqualizationComplete+ EqualizationPhase1+ EqualizationPhase2+ EqualizationPhase3+`**, and live `vfio-pci` reset + root port retrain (`0xb0 |= 0x20`) verified **`8.0 GT/s PCIe x16`** on both `00:01.0` and `01:00.0` with zero AER/CE/UE/Xid errors (the NVIDIA vGPU host driver simply downclocks speed from `8.0 GT/s` to `2.5 GT/s` at idle `P8` while keeping width fixed at `x16`).
