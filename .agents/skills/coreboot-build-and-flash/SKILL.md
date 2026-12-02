---
name: coreboot-build-and-flash
description: >-
  Build ASUS P8C WS coreboot + MrChromebox EDK2 ROMs on 192.168.1.15 and
  dump, inspect, flash, and verify Winbond W25Q64BV/CV/FV chips via CH341A
  on 192.168.1.28.
---

# ASUS P8C WS Coreboot Build & CH341A Flash Workflow

## Hosts

- **Build Host**: `zero@192.168.1.15` (`/home/zero/coreboot-work/p8c-ws/`)
- **CH341A & Serial Host**: `zero@192.168.1.28` (`~/p8c-ws-flash/`, CH341A `1a86:5512` + `flashrom` + `libusb-1.0`)
- **Target Board**: `zero@192.168.1.27`
- **SPI Chip Part**: Winbond `W25Q64BV/W25Q64CV/W25Q64FV` (`8 MiB`) — pass `-c "W25Q64BV/W25Q64CV/W25Q64FV"` to `flashrom`.

## Active ROM Variants (`8,388,608` B)

1. **`coreboot-p8c-ws-minimal-me-full.rom`** (`configs/p8c-ws-8mb-minimal-me.defconfig`):
   - `96 KiB` minimal ME (`0x1000..0x18fff`, `AltMeDisable=1`, unlocked `FLMSTR1=0xffff0000`) + `5.0 MB` free CBFS.
   - Must be written initially via external SPI (`ch341a_spi`) because stock `FLREG2` locks internal ME/IFD writes.
2. **`coreboot-p8c-ws-mecleaned-compat-full.rom`** (`configs/p8c-ws-8mb-mecleaned-compat.defconfig`):
   - Stock-size `1.5 MiB` ME (`0x1000..0x17ffff`, `me_cleaner -S -d` `AltMeDisable=1`, unlocked `FLMSTR1=0xffff0000`).

## Pre-Flash Backup & Verification Rules

1. **Always read twice & compare SHA-256** before modifying a stock chip:
   ```bash
   sudo flashrom -p ch341a_spi -c "W25Q64BV/W25Q64CV/W25Q64FV" -r dump1.bin
   sudo flashrom -p ch341a_spi -c "W25Q64BV/W25Q64CV/W25Q64FV" -r dump2.bin
   sha256sum dump1.bin dump2.bin
   ```
2. **Record `RDID` / `SR1` / `SR2` / `SR3` before and after flashing**:
   ```bash
   sudo python3 scripts/ch341a-w25q64-qe.py
   ```
   ASUS P8C WS (Intel C216 / 7-series) uses single-bit SPI (`FLCOMP` Dual Output Fast Read = `0`, no Quad SPI) and ships with **`QE=0` (`SR2=0x00`)** — do **not** run `--set-qe` on P8C WS (only restore `--set-qe` if a stock dump actually reported `QE=1`).
3. **Flash + Verify** (`flashrom` 1.6 automatically verifies after `-w`):
   ```bash
   sudo flashrom -p ch341a_spi -c "W25Q64BV/W25Q64CV/W25Q64FV" -w coreboot-p8c-ws-minimal-me-full.rom
   ```
4. **Subsequent Internal BIOS Updates (Once Unlocked Coreboot Is Running)**:
   Coreboot boots with `FLMSTR1=0xffff0000` and `BOOTMEDIA_LOCK_NONE`, so future BIOS-region (`FREG1`) updates can be flashed directly on the P8C WS host without removing the chip:
   ```bash
   sudo flashrom -p internal -c "W25Q64BV/W25Q64CV/W25Q64FV" --ifd -i bios -w coreboot-p8c-ws-minimal-me-full.rom
   ```
