#!/usr/bin/env python3
"""Serial console helper for ASUS P8C WS COM1 via zero@192.168.1.28:/dev/ttyUSB0."""

import argparse
import os
import pathlib
import select
import subprocess
import sys
import time

DEFAULT_SERIAL_HOST = "192.168.1.28"
DEFAULT_SERIAL_DEV = "/dev/ttyUSB0"

KEY_BYTES = {
    "esc": b"\x1b",
    "del": b"\x1b[3~",
    "enter": b"\r",
    "f2": b"\x1bOQ",
}


def is_local_mode(args: argparse.Namespace) -> bool:
    if args.local:
        return True
    return sys.platform != "win32" and args.serial_host == DEFAULT_SERIAL_HOST and os.path.exists(args.dev)


def ssh_run(host: str, remote_cmd: str, stdin_text: str | None = None, check: bool = True) -> subprocess.CompletedProcess:
    cmd = ["ssh", "-o", "BatchMode=yes", host, remote_cmd]
    return subprocess.run(
        cmd,
        input=stdin_text.encode("utf-8") if stdin_text is not None else None,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        check=check,
    )


def cmd_status(args: argparse.Namespace) -> int:
    script = f"""
id
ls -la {args.dev} /dev/serial/by-id/ 2>&1 || true
fuser -v {args.dev} 2>&1 || true
stty -F {args.dev} 115200 cs8 -cstopb -parenb raw -echo && echo "STTY_OK=1"
""".strip()
    if is_local_mode(args):
        proc = subprocess.run(["bash", "-s"], input=script.encode("utf-8"), check=False)
        return proc.returncode
    proc = ssh_run(args.serial_host, "tr -d '\\r' | bash -s", stdin_text=script, check=False)
    sys.stdout.write(proc.stdout.decode("utf-8", errors="replace"))
    if proc.stderr:
        sys.stderr.write(proc.stderr.decode("utf-8", errors="replace"))
    return proc.returncode


def _run_capture_local(dev: str, duration: float, send_bytes: bytes, out_file: pathlib.Path | None) -> int:
    import termios

    subprocess.run(["stty", "-F", dev, "115200", "cs8", "-cstopb", "-parenb", "raw", "-echo"], check=True)
    fd = os.open(dev, os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
    termios.tcflush(fd, termios.TCIOFLUSH)
    collected = bytearray()
    start = time.monotonic()
    last_send = 0.0
    try:
        while time.monotonic() - start < duration:
            if send_bytes and (time.monotonic() - last_send) >= 0.4:
                try:
                    os.write(fd, send_bytes)
                except OSError:
                    pass
                last_send = time.monotonic()
            r, _, _ = select.select([fd], [], [], 0.2)
            if r:
                try:
                    chunk = os.read(fd, 4096)
                    if chunk:
                        collected.extend(chunk)
                        sys.stdout.buffer.write(chunk)
                        sys.stdout.buffer.flush()
                except BlockingIOError:
                    pass
    except KeyboardInterrupt:
        pass
    finally:
        os.close(fd)

    if out_file:
        out_file.parent.mkdir(parents=True, exist_ok=True)
        out_file.write_bytes(bytes(collected))
        print(f"\n[saved {len(collected)} bytes to {out_file}]")
    return 0


def cmd_capture(args: argparse.Namespace) -> int:
    send_bytes = KEY_BYTES[args.send_key] if args.send_key else b""
    out_file = pathlib.Path(args.outfile) if args.outfile else None
    if is_local_mode(args):
        return _run_capture_local(args.dev, float(args.duration), send_bytes, out_file)

    send_hex = send_bytes.hex()
    remote_py = f"""
import os, select, subprocess, sys, termios, time

dev = {args.dev!r}
duration = {float(args.duration)!r}
send_bytes = bytes.fromhex({send_hex!r})

subprocess.run(['stty', '-F', dev, '115200', 'cs8', '-cstopb', '-parenb', 'raw', '-echo'], check=True)
fd = os.open(dev, os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
termios.tcflush(fd, termios.TCIOFLUSH)

start = time.monotonic()
last_send = 0.0
try:
    while time.monotonic() - start < duration:
        if send_bytes and (time.monotonic() - last_send) >= 0.4:
            try:
                os.write(fd, send_bytes)
            except OSError:
                pass
            last_send = time.monotonic()
        r, _, _ = select.select([fd], [], [], 0.2)
        if r:
            try:
                chunk = os.read(fd, 4096)
                if chunk:
                    sys.stdout.buffer.write(chunk)
                    sys.stdout.buffer.flush()
            except BlockingIOError:
                pass
finally:
    os.close(fd)
""".lstrip()

    cmd = ["ssh", "-o", "BatchMode=yes", args.serial_host, "python3 -"]
    if out_file:
        out_file.parent.mkdir(parents=True, exist_ok=True)

    proc = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=sys.stderr)
    assert proc.stdin is not None and proc.stdout is not None
    proc.stdin.write(remote_py.encode("utf-8"))
    proc.stdin.close()

    collected = bytearray()
    try:
        while True:
            data = proc.stdout.read(256)
            if not data:
                break
            collected.extend(data)
            sys.stdout.buffer.write(data)
            sys.stdout.buffer.flush()
    except KeyboardInterrupt:
        proc.terminate()
    rc = proc.wait()

    if out_file:
        out_file.write_bytes(bytes(collected))
        print(f"\n[saved {len(collected)} bytes to {out_file}]")
    return rc


def _run_send_local(dev: str, payload: bytes, wait_s: float, pace_s: float) -> int:
    import termios

    subprocess.run(["stty", "-F", dev, "115200", "cs8", "-cstopb", "-parenb", "raw", "-echo"], check=True)
    fd = os.open(dev, os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
    termios.tcflush(fd, termios.TCIOFLUSH)
    try:
        for b in payload:
            os.write(fd, bytes([b]))
            if pace_s > 0:
                time.sleep(pace_s)
        end = time.monotonic() + wait_s
        while time.monotonic() < end:
            r, _, _ = select.select([fd], [], [], 0.15)
            if r:
                try:
                    chunk = os.read(fd, 4096)
                    if chunk:
                        sys.stdout.buffer.write(chunk)
                        sys.stdout.buffer.flush()
                except BlockingIOError:
                    pass
    finally:
        os.close(fd)
    return 0


def cmd_send(args: argparse.Namespace) -> int:
    payload = KEY_BYTES[args.key] if args.key else (args.text + ("\r" if not args.no_cr else "")).encode("utf-8")
    wait_s = float(args.wait)
    pace_s = float(args.pace_ms) / 1000.0
    if is_local_mode(args):
        return _run_send_local(args.dev, payload, wait_s, pace_s)

    remote_py = f"""
import os, select, subprocess, sys, termios, time

dev = {args.dev!r}
payload = bytes.fromhex({payload.hex()!r})
wait_s = {wait_s!r}
pace_s = {pace_s!r}

subprocess.run(['stty', '-F', dev, '115200', 'cs8', '-cstopb', '-parenb', 'raw', '-echo'], check=True)
fd = os.open(dev, os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
termios.tcflush(fd, termios.TCIOFLUSH)

try:
    for b in payload:
        os.write(fd, bytes([b]))
        if pace_s > 0:
            time.sleep(pace_s)
    end = time.monotonic() + wait_s
    while time.monotonic() < end:
        r, _, _ = select.select([fd], [], [], 0.15)
        if r:
            try:
                chunk = os.read(fd, 4096)
                if chunk:
                    sys.stdout.buffer.write(chunk)
                    sys.stdout.buffer.flush()
            except BlockingIOError:
                pass
finally:
    os.close(fd)
""".lstrip()
    proc = ssh_run(args.serial_host, "python3 -", stdin_text=remote_py, check=False)
    sys.stdout.buffer.write(proc.stdout)
    sys.stdout.buffer.flush()
    if proc.stderr:
        sys.stderr.write(proc.stderr.decode("utf-8", errors="replace"))
    return proc.returncode


def cmd_interactive(args: argparse.Namespace) -> int:
    if is_local_mode(args):
        import termios
        import tty

        print(f"Connected interactively to {args.dev} (115200 8N1 raw, Ctrl+] to exit)...")
        subprocess.run(["stty", "-F", args.dev, "115200", "cs8", "-cstopb", "-parenb", "raw", "-echo"], check=True)
        fd = os.open(args.dev, os.O_RDWR | os.O_NOCTTY)
        old = termios.tcgetattr(0)
        tty.setraw(0)
        try:
            while True:
                r, _, _ = select.select([0, fd], [], [])
                if 0 in r:
                    d = os.read(0, 64)
                    if not d or b"\x1d" in d:
                        break
                    for x in d:
                        os.write(fd, bytes([x]))
                        time.sleep(0.005)
                if fd in r:
                    d = os.read(fd, 4096)
                    if not d:
                        break
                    os.write(1, d)
        finally:
            termios.tcsetattr(0, termios.TCSADRAIN, old)
            os.close(fd)
        return 0

    remote_cmd = (
        f"stty -F {args.dev} 115200 cs8 -cstopb -parenb raw -echo && "
        f"exec python3 -c \"import os,sys,tty,termios,select,time; "
        f"fd=os.open('{args.dev}',os.O_RDWR|os.O_NOCTTY); "
        f"old=termios.tcgetattr(0); tty.setraw(0); "
        f"try:\\n"
        f" while True:\\n"
        f"  r,_,_=select.select([0,fd],[],[])\\n"
        f"  if 0 in r:\\n"
        f"   d=os.read(0,64)\\n"
        f"   if not d or b'\\\\x1d' in d: break\\n"
        f"   for x in d: os.write(fd,bytes([x])); time.sleep(0.005)\\n"
        f"  if fd in r:\\n"
        f"   d=os.read(fd,4096)\\n"
        f"   if not d: break\\n"
        f"   os.write(1,d)\\n"
        f"finally: termios.tcsetattr(0,termios.TCSADRAIN,old); os.close(fd)\""
    )
    print(f"Connecting interactively to {args.serial_host}:{args.dev} (115200 8N1 raw, Ctrl+] to exit)...")
    return subprocess.call(["ssh", "-t", "-o", "BatchMode=yes", args.serial_host, remote_cmd])


def build_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(description="ASUS P8C WS COM1 serial helper via 192.168.1.34")
    p.add_argument("--serial-host", default=DEFAULT_SERIAL_HOST, help="SSH host with USB-serial adapter")
    p.add_argument("--dev", default=DEFAULT_SERIAL_DEV, help="Serial device on serial-host")
    p.add_argument("--local", action="store_true", help="Operate directly on local serial device without SSH")

    sub = p.add_subparsers(dest="command", required=True)
    sub.add_parser("status", help="Check /dev/ttyUSB0 permissions, locks, and 115200 stty")

    cap = sub.add_parser("capture", help="Capture serial output from P8C WS COM1")
    cap.add_argument("--duration", type=float, default=60.0, help="Capture duration in seconds")
    cap.add_argument("--outfile", help="Optional local path to save raw capture bytes")
    cap.add_argument("--send-key", choices=sorted(KEY_BYTES), help="Periodically send key during capture")

    snd = sub.add_parser("send", help="Send paced text or hotkey and print response")
    grp = snd.add_mutually_exclusive_group(required=True)
    grp.add_argument("--text", help="Command/text string to send")
    grp.add_argument("--key", choices=sorted(KEY_BYTES), help="Hotkey to send")
    snd.add_argument("--no-cr", action="store_true", help="Do not append CR to --text")
    snd.add_argument("--wait", type=float, default=3.0, help="Seconds to wait for response")
    snd.add_argument("--pace-ms", type=float, default=5.0, help="Per-byte TX pacing delay in ms (EDK2 FIFO safety)")

    sub.add_parser("interactive", help="Open live interactive serial console (Ctrl+] to exit)")
    return p


def main() -> int:
    args = build_parser().parse_args()
    if args.command == "status":
        return cmd_status(args)
    if args.command == "capture":
        return cmd_capture(args)
    if args.command == "send":
        return cmd_send(args)
    if args.command == "interactive":
        return cmd_interactive(args)
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
