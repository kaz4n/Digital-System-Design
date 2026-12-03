#!/usr/bin/env python3
"""DAC loopback test: PWM DAC (JB1) -> RC filter -> XADC VAUX10, logged from the telemetry.

Records `dac` (commanded code) and `dac_meas` (XADC code of the RC node) from every
frame on the Nexys USB-UART, then:
  - lag-compensated linear fit  dac_meas = gain * dac + offset
    (ideal gain = 0.825: divider 10k/40k x 3.3 V over the 1.0 V XADC range)
  - gain error, offset, max deviation from the fit (linearity)
  - noise on the measurement (std of residual)
Writes docs/evidence/<tag>.csv, <tag>.png and <tag>_summary.txt.

Usage: python3 tools/loopback_test.py [--seconds 20] [--port /dev/ttyUSB1] [--tag loopback_triangle]
       python3 tools/loopback_test.py --csv docs/evidence/loopback_triangle.csv   (re-plot)
"""
import argparse
import os
import time

import matplotlib
matplotlib.use("Agg")
import sys as _sys, os as _os
_sys.path.insert(0, _os.path.dirname(_os.path.abspath(__file__)))
import plotstyle  # noqa: E402
plotstyle.apply()
import matplotlib.pyplot as plt  # noqa: E402
import numpy as np  # noqa: E402

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
EVID = os.path.join(ROOT, "docs", "evidence")
IDEAL_GAIN = 0.825
SRC = ["roll", "light", "wheel A", "triangle"]


def record(port, seconds):
    import serial
    from telemetry_dump import BAUD, Decoder
    s = serial.Serial(port, BAUD, timeout=0.1)
    s.reset_input_buffer()
    d, rows, t_end = Decoder(), [], time.time() + seconds
    while time.time() < t_end:
        for f in d.feed(s.read(4096)):
            rows.append((time.time(), f["frame_count"] & 0xFFFF, f["dac"], f["dac_meas"], f["status2"] & 3,
                         f["roll"] / 128.0, f["dac_rate"], f["xadc_rate"]))
    return rows


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--seconds", type=float, default=20)
    ap.add_argument("--port", default="/dev/ttyUSB1")
    ap.add_argument("--tag", default="loopback_triangle")
    ap.add_argument("--csv")
    a = ap.parse_args()
    tag = a.tag
    if a.csv:
        tag = os.path.splitext(os.path.basename(a.csv))[0]
        arr = np.genfromtxt(a.csv, delimiter=",", names=True)
        rows = list(zip(*(arr[n] for n in arr.dtype.names)))
    else:
        rows = record(a.port, a.seconds)
        with open(os.path.join(EVID, tag + ".csv"), "w") as f:
            f.write("host_time,frame_count,dac,dac_meas,dac_source,roll_deg,dac_rate,xadc_rate\n")
            for r in rows:
                f.write(",".join(str(x) for x in r) + "\n")
    t = np.array([r[0] for r in rows]); t -= t[0]
    cmd = np.array([r[2] for r in rows], float)
    meas = np.array([r[3] for r in rows], float)
    src = int(rows[-1][4])

    # RC lag: find the frame delay that best aligns meas with cmd (frames are 20 ms apart)
    best = (0, -1)
    for k in range(0, 15):
        c = np.corrcoef(cmd[:len(cmd) - k], meas[k:])[0, 1] if k else np.corrcoef(cmd, meas)[0, 1]
        if c > best[1]:
            best = (k, c)
    k = best[0]
    x, y = (cmd[:len(cmd) - k], meas[k:]) if k else (cmd, meas)
    gain, off = np.polyfit(x, y, 1)
    res = y - (gain * x + off)
    txt = (f"loopback '{tag}' (DAC source {src} = {SRC[src]}): {len(rows)} frames over {t[-1]:.1f} s\n"
           f"  RC lag (best alignment): {k} frames = {k * 20} ms (tau = 75 ms expected)\n"
           f"  fit: dac_meas = {gain:.4f} * dac + {off:.1f}   (ideal gain {IDEAL_GAIN}, gain error "
           f"{100 * (gain / IDEAL_GAIN - 1):+.2f} %, offset {off:.1f} LSB = {off / 4.096:.2f} mV)\n"
           f"  linearity: max |residual| {np.max(np.abs(res)):.1f} LSB ({np.max(np.abs(res)) / 4.096:.2f} mV), "
           f"rms {np.sqrt(np.mean(res ** 2)):.1f} LSB, correlation {best[1]:.5f}\n"
           f"  FPGA-counted rates during the test: DAC {int(rows[-1][6])}/s, XADC {int(rows[-1][7])}/s")
    print(txt)
    with open(os.path.join(EVID, tag + "_summary.txt"), "w") as f:
        f.write(txt + "\n")

    fig, (a1, a2) = plt.subplots(1, 2, figsize=(12, 4), gridspec_kw={"width_ratios": [1.6, 1]})
    v = lambda code: code / 4096.0      # XADC code -> volts (1.0 V full scale)
    a1.plot(t, v(cmd * IDEAL_GAIN), lw=1.2, label="commanded: code × 0.825 V / 4096")
    a1.plot(t, v(meas), lw=1.2, label="measured: XADC VAUX10 (loopback)")
    a1.set_xlabel("time (s)"); a1.set_ylabel("RC node voltage (V)")
    a1.set_title(f"PWM DAC → RC filter → XADC, source: {SRC[src]}", fontsize=10)
    a1.legend(fontsize=8)
    a2.plot(x, y, ".", ms=2, alpha=.5, label="frames")
    xx = np.array([0, 4095])
    a2.plot(xx, gain * xx + off, "C3", lw=1, label=f"fit: {gain:.4f}·code {off:+.1f}")
    a2.plot(xx, IDEAL_GAIN * xx, "k--", lw=0.8, label="ideal 0.825·code")
    a2.set_xlabel("commanded DAC code"); a2.set_ylabel("measured XADC code")
    a2.set_title(f"lag-compensated ({k * 20} ms): max deviation {np.max(np.abs(res)):.0f} LSB", fontsize=10)
    a2.legend(fontsize=8)
    fig.tight_layout()
    fig.savefig(os.path.join(EVID, tag + ".png"), dpi=150)


if __name__ == "__main__":
    main()
