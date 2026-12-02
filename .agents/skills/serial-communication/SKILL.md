---
name: serial-communication
description: >-
  Capture Coreboot, EDK2 UEFI, iPXE, and OS serial console boot logs, send
  paced hotkeys/commands (ESC for UEFI Setup, DEL for Boot Menu), and open
  an interactive runtime console between ASUS P8C WS COM1 (0x3f8, NCT6776F)
  and zero@192.168.1.28 (/dev/ttyUSB0, CH340).
---

# Serial Communication for ASUS P8C WS

Use [`scripts/p8c_serial.py`](./scripts/p8c_serial.py) for `115200 8N1` serial console capture, paced UEFI/iPXE commands, and interactive runtime access over SSH (`192.168.1.28`).

## Hardware & Wiring Topology

- **Target Board**: ASUS `P8C WS` (`C216` PCH + Nuvoton `NCT6776F` @ `0x2e`)
  - Super I/O `COM1` (`LDN 0x02`): `0x03f8`, IRQ `4` (`/dev/ttyS0` in Linux)
- **Serial Capture / Runtime Host**: `zero@192.168.1.28` (Linux `x86_64`, `dialout`)
  - Adapter: QinHeng `CH340` (`1a86:7523`, `/dev/serial/by-id/usb-1a86_USB2.0-Ser_-if00-port0` -> `/dev/ttyUSB0`)
- **Serial Parameters**: `115200 8N1`, raw, no hardware/software flow control (`-crtscts`, `raw -echo`).

## Operational Rules

1. **EDK2 / iPXE 16-Byte 16550 FIFO Pacing (`5 ms/byte`)**:
   In UEFI `Shell>`, CFR setup, and `iPXE>`, EDK2 polls the `NCT6776F` 16550 UART 16-byte RX FIFO without RTS/CTS. `p8c_serial.py send` and `interactive` automatically pace every TX byte by `5 ms` so multi-character commands are never truncated.
2. **Echo-Loop Prevention (`raw -echo`)**:
   Every command configures `stty -F /dev/ttyUSB0 115200 cs8 -cstopb -parenb raw -echo` before opening the port.
3. **Always Verify Port Status Before Power-On**:
   - From Windows PowerShell (`p8c-ws` workspace):
     ```powershell
     python ".agents/skills/serial-communication/scripts/p8c_serial.py" status
     ```
   - Directly on `zero@ubuntu-26` (`192.168.1.28`):
     ```bash
     python3 ~/p8c-ws-flash/p8c_serial.py status
     ```
4. **Capture Live Coreboot + EDK2 + OS Boot Logs**:
   Start capture **before** powering on or resetting the board:
   - From Windows PowerShell (`p8c-ws` workspace):
     ```powershell
     python ".agents/skills/serial-communication/scripts/p8c_serial.py" capture --duration 90 --outfile "coreboot_prep/bootlog.txt"
     ```
   - Directly on `zero@ubuntu-26` (`192.168.1.28`):
     ```bash
     python3 ~/p8c-ws-flash/p8c_serial.py capture --duration 180 --outfile ~/p8c-ws-flash/bootlog.txt
     ```
5. **Enter UEFI Setup (`ESC`) or Boot Menu (`DEL`)**:
   ```powershell
   python ".agents/skills/serial-communication/scripts/p8c_serial.py" capture --duration 45 --send-key esc --outfile "coreboot_prep/uefi-setup.txt"
   python ".agents/skills/serial-communication/scripts/p8c_serial.py" capture --duration 45 --send-key del --outfile "coreboot_prep/boot-menu.txt"
   ```
6. **Send Runtime Commands or Open Live Interactive Console**:
   - From Windows PowerShell:
     ```powershell
     python ".agents/skills/serial-communication/scripts/p8c_serial.py" send --text "pci" --wait 3
     python ".agents/skills/serial-communication/scripts/p8c_serial.py" interactive
     ```
   - Directly on `zero@ubuntu-26` (`192.168.1.28`):
     ```bash
     python3 ~/p8c-ws-flash/p8c_serial.py interactive
     ```
   *(Or directly from `192.168.1.28`: `screen /dev/ttyUSB0 115200` — note `screen` sends bursts without 5 ms pacing unless typed manually.)*
