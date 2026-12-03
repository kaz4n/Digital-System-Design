#!/usr/bin/env python3
"""Frame-loss test with two independent receivers.

  receiver 1: the ESP32 (its own parser), per-frame log lines over USB Serial
              F,<frame_count>,<latency_us>,<frames_ok>,<crc_errors>,<header_errors>,<lost_frames>
  receiver 2: the laptop, decoding the copy of the same UART stream that the
              FPGA sends to the Nexys USB-UART (tools/telemetry_dump.py decoder)

Loss = expected - received, expected = last frame_count - first frame_count + 1
(16-bit counter unwrapped). Raw logs go to docs/evidence/ as CSV.

Usage: python3 tools/loss_test.py [--seconds 210] [--esp /dev/ttyACM0] [--fpga /dev/ttyUSB1] [--tag name]
"""
import argparse
import os
import threading
import time

import serial

from telemetry_dump import BAUD, Decoder

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
EVID = os.path.join(ROOT, "docs", "evidence")


def unwrap(counts):
    out, base, prev = [], 0, None
    for c in counts:
        if prev is not None and c < prev - 30000:
            base += 65536
        out.append(c + base)
        prev = c
    return out


def stats(name, counts, extra=""):
    if len(counts) < 2:
        return f"{name}: not enough frames ({len(counts)})"
    u = unwrap(counts)
    expected = u[-1] - u[0] + 1
    received = len(set(u))
    lost = expected - received
    return (f"{name}: received {received} of {expected} frames "
            f"({u[0] & 0xFFFF}..{u[-1] & 0xFFFF}), lost {lost} = {100.0 * lost / expected:.4f} % {extra}")


def esp_reader(port, seconds, rows, stop):
    s = serial.Serial(port, 115200, timeout=0.2)
    s.reset_input_buffer()
    s.write(b"L")                         # per-frame log on
    buf = b""
    t_end = time.time() + seconds
    while time.time() < t_end and not stop.is_set():
        buf += s.read(4096)
        *lines, buf = buf.split(b"\n")
        for ln in lines:
            ln = ln.strip().decode(errors="replace")
            if ln.startswith("F,"):
                p = ln.split(",")
                if len(p) == 7:
                    rows.append((time.time(), *map(int, p[1:])))
    s.write(b"L")                         # per-frame log off
    s.close()


def fpga_reader(port, seconds, rows, dec, stop):
    s = serial.Serial(port, BAUD, timeout=0.1)
    s.reset_input_buffer()
    t_end = time.time() + seconds
    while time.time() < t_end and not stop.is_set():
        for f in dec.feed(s.read(4096)):
            rows.append((time.time(), f["frame_count"] & 0xFFFF))
    s.close()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--seconds", type=float, default=210)
    ap.add_argument("--esp", default="/dev/ttyACM0")
    ap.add_argument("--fpga", default="/dev/ttyUSB1")
    ap.add_argument("--tag", default="loss")
    a = ap.parse_args()
    os.makedirs(EVID, exist_ok=True)
    esp_rows, fpga_rows, dec, stop = [], [], Decoder(), threading.Event()
    th = [threading.Thread(target=esp_reader, args=(a.esp, a.seconds, esp_rows, stop)),
          threading.Thread(target=fpga_reader, args=(a.fpga, a.seconds, fpga_rows, dec, stop))]
    for t in th:
        t.start()
    try:
        for t in th:
            t.join()
    except KeyboardInterrupt:
        stop.set()
        for t in th:
            t.join()

    with open(os.path.join(EVID, f"{a.tag}_esp32.csv"), "w") as f:
        f.write("host_time,frame_count,latency_us,frames_ok,crc_errors,header_errors,lost_frames\n")
        for r in esp_rows:
            f.write(f"{r[0]:.4f}," + ",".join(map(str, r[1:])) + "\n")
    with open(os.path.join(EVID, f"{a.tag}_usbuart.csv"), "w") as f:
        f.write("host_time,frame_count\n")
        for r in fpga_rows:
            f.write(f"{r[0]:.4f},{r[1]}\n")

    lines = [f"loss test '{a.tag}', {a.seconds:.0f} s, {time.strftime('%Y-%m-%d %H:%M:%S')}"]
    if esp_rows:
        d = [esp_rows[-1][i] - esp_rows[0][i] for i in (4, 5, 6)]
        lines.append(stats("ESP32 (D0 UART, firmware parser)", [r[1] for r in esp_rows],
                           f"| during test: crc_errors +{d[0]}, header_errors +{d[1]}, parser lost_frames +{d[2]}"))
    lines.append(stats("Laptop (Nexys USB-UART, Python decoder)", [r[1] for r in fpga_rows],
                       f"| crc errors {dec.bad}"))
    txt = "\n".join(lines)
    print(txt)
    with open(os.path.join(EVID, f"{a.tag}_summary.txt"), "w") as f:
        f.write(txt + "\n")


if __name__ == "__main__":
    main()
