#!/usr/bin/env python3
"""End-to-end latency report from an ESP32 per-frame log (tools/loss_test.py CSV).

latency_us = time from the FPGA latching a frame's data (JA4 strobe, ESP32
interrupt on D2) to the ESP32 having received and CRC-checked that frame.
Expected: 66 bytes x 10 bits / 460800 baud = 1.43 ms on the wire + ESP32
UART FIFO timeout and task scheduling (<= ~1-2 ms).

Usage: python3 tools/latency_report.py docs/evidence/latency_esp32.csv
"""
import os
import sys

import matplotlib
matplotlib.use("Agg")
import sys as _sys, os as _os
_sys.path.insert(0, _os.path.dirname(_os.path.abspath(__file__)))
import plotstyle  # noqa: E402
plotstyle.apply()
import matplotlib.pyplot as plt  # noqa: E402
import numpy as np  # noqa: E402

path = sys.argv[1] if len(sys.argv) > 1 else "docs/evidence/latency_esp32.csv"
arr = np.genfromtxt(path, delimiter=",", names=True)
lat = arr["latency_us"]
lat = lat[lat > 0] / 1000.0
wire = 66 * 10 / 460800 * 1000   # 460800 baud since the final pass
p = np.percentile(lat, [50, 99])
txt = (f"latency from {os.path.basename(path)}: {len(lat)} frames\n"
       f"  min {lat.min():.2f} ms, mean {lat.mean():.2f} ms, median {p[0]:.2f} ms, 99th {p[1]:.2f} ms, "
       f"max {lat.max():.2f} ms  (target < 10 ms: {'MET' if lat.max() < 10 else 'NOT MET'})\n"
       f"  frame on the wire = {wire:.2f} ms; ESP32 overhead median {p[0] - wire:.2f} ms")
print(txt)
base = os.path.splitext(path)[0]
with open(base + "_latency_summary.txt", "w") as f:
    f.write(txt + "\n")
fig, ax = plt.subplots(figsize=(8, 3.6))
ax.hist(lat, bins=60, color="C0")
ax.axvline(wire, color="k", ls="--", lw=1, label=f"UART frame time {wire:.2f} ms")
ax.axvline(10, color="C3", lw=1.5, label="target 10 ms")
ax.set_xlabel("FPGA sample latch → ESP32 frame parsed (ms)")
ax.set_ylabel("frames")
ax.set_title(f"End-to-end latency, {len(lat)} frames: median {p[0]:.2f} ms, max {lat.max():.2f} ms", fontsize=10)
ax.legend(fontsize=8)
fig.tight_layout()
fig.savefig(base + "_latency.png", dpi=150)
