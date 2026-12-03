#!/usr/bin/env python3
"""ESP32 ADC as a slow oscilloscope: A0 (the DAC RC node) sampled at 1 kHz.

Sends 'A' to the bridge firmware, records lines  A,<micros>,<millivolts>,
sends 'A' again to stop. Second, independent measurement of the DAC waveform
(the first is the FPGA's own XADC loopback).
Writes docs/evidence/<tag>.csv / .png / _summary.txt

Usage: python3 tools/esp32_scope.py [--seconds 5] [--port /dev/ttyACM0] [--tag esp32_scope_triangle]
"""
import argparse
import os
import time

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402
import numpy as np  # noqa: E402
import serial  # noqa: E402

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
EVID = os.path.join(ROOT, "docs", "evidence")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--seconds", type=float, default=5)
    ap.add_argument("--port", default="/dev/ttyACM0")
    ap.add_argument("--tag", default="esp32_scope_triangle")
    a = ap.parse_args()
    s = serial.Serial(a.port, 115200, timeout=0.2)
    s.reset_input_buffer()
    s.write(b"A")
    rows, buf, t_end = [], b"", time.time() + a.seconds
    while time.time() < t_end:
        buf += s.read(8192)
        *lines, buf = buf.split(b"\n")
        for ln in lines:
            p = ln.strip().split(b",")
            if len(p) == 3 and p[0] == b"A":
                try:
                    rows.append((int(p[1]), int(p[2])))
                except ValueError:
                    pass
    s.write(b"A")
    s.close()
    if len(rows) < 10:
        raise SystemExit("no scope samples (is the bridge firmware running?)")
    us = np.array([r[0] for r in rows], float)
    mv = np.array([r[1] for r in rows], float)
    t = (us - us[0]) / 1e6
    dt = np.diff(us)
    with open(os.path.join(EVID, a.tag + ".csv"), "w") as f:
        f.write("micros,millivolts\n")
        for r in rows:
            f.write(f"{r[0]},{r[1]}\n")
    # period from zero crossings of (mv - mean)
    z = np.where(np.diff(np.sign(mv - mv.mean())) > 0)[0]
    per = np.diff(t[z]) if len(z) > 2 else np.array([float("nan")])
    per = per[per > 0.2]
    txt = (f"ESP32 scope '{a.tag}': {len(rows)} samples in {t[-1]:.2f} s "
           f"(sample interval mean {dt.mean():.0f} us, max {dt.max():.0f} us)\n"
           f"  min {mv.min():.0f} mV, max {mv.max():.0f} mV, peak-peak {mv.max() - mv.min():.0f} mV "
           f"(DAC full scale at the node = 825 mV)\n"
           f"  period {np.median(per) if len(per) else float('nan'):.3f} s (triangle: 1.024 s)")
    print(txt)
    with open(os.path.join(EVID, a.tag + "_summary.txt"), "w") as f:
        f.write(txt + "\n")
    fig, ax = plt.subplots(figsize=(10, 3.2))
    ax.plot(t, mv, lw=0.8)
    ax.set_xlabel("time (s)"); ax.set_ylabel("A0 (mV)")
    ax.set_title("ESP32 ADC on the DAC RC node, 1 kHz sampling (independent of the FPGA)", fontsize=10)
    fig.tight_layout()
    fig.savefig(os.path.join(EVID, a.tag + ".png"), dpi=150)


if __name__ == "__main__":
    main()
