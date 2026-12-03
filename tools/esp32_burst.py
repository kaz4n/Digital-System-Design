#!/usr/bin/env python3
"""10 kS/s burst capture of the DAC RC node with the ESP32 ADC (Serial 'B' in the bridge firmware).

The firmware samples A0 every 100 us into RAM (10 000 samples = 1 s), then prints them, so the
spacing is exact even though USB is slower. Plots the full second (one triangle period) and a
20 ms zoom that shows the PWM ripple and ADC noise on the RC node.
Usage: python3 tools/esp32_burst.py [--port /dev/ttyACM0] [--tag esp32_burst]
Writes docs/evidence/<tag>.csv, <tag>.png, <tag>_summary.txt
"""
import argparse
import os
import time

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402
import numpy as np  # noqa: E402
import serial  # noqa: E402

import plotstyle  # noqa: E402

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
EV = os.path.join(ROOT, "docs", "evidence")


def load(path):
    rows = [r for r in open(path) if r[0].isdigit()]
    return 100, np.array([float(r.split(",")[1]) for r in rows])


def capture(port):
    s = serial.Serial(port, 115200, timeout=0.5)
    s.reset_input_buffer()
    s.write(b"B")
    t_end, lines, buf, started, period = time.time() + 20, [], b"", False, None
    while time.time() < t_end:
        buf += s.read(65536)
        *ls, buf = buf.split(b"\n")
        for ln in ls:
            ln = ln.strip()
            if ln.startswith(b"S,"):
                started, period, lines = True, int(ln.split(b",")[1]), []
            elif started and ln == b"E":
                return period, np.array(lines, float)
            elif started and ln.isdigit():
                lines.append(int(ln))
    raise SystemExit("no burst received")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", default="/dev/ttyACM0")
    ap.add_argument("--tag", default="esp32_burst")
    ap.add_argument("--csv", help="re-plot an existing capture instead of recording")
    a = ap.parse_args()
    period_us, mv = load(a.csv) if a.csv else capture(a.port)
    t = np.arange(len(mv)) * period_us / 1e6
    with open(os.path.join(EV, a.tag + ".csv") if not a.csv else os.devnull, "w") as f:
        f.write(f"# sample period {period_us} us\nt_s,millivolts\n")
        for ti, v in zip(t, mv):
            f.write(f"{ti:.5f},{int(v)}\n")
    k = 15
    med = np.convolve(mv, np.ones(2 * k + 1) / (2 * k + 1), mode="same")
    m = med[k:-k]
    vmax, vmin = m.max(), m.min()
    # period of the triangle = 2 x (time between its maximum and its minimum) in the smoothed trace
    period = 2 * abs(t[k + int(np.argmax(m))] - t[k + int(np.argmin(m))])
    # noise in a 20 ms window on a slope: rms of residual to a straight line
    c = len(mv) // 4
    w = slice(c, c + int(0.02 / (period_us / 1e6)))
    tt, vv = t[w], mv[w]
    fit = np.polyfit(tt, vv, 1)
    res = vv - np.polyval(fit, tt)
    txt = (f"ESP32 burst '{a.tag}': {len(mv)} samples at {1e6 / period_us:.0f} S/s ({period_us} us)\n"
           f"  smoothed Vmax {vmax:.0f} mV, Vmin {vmin:.0f} mV, Vpp {vmax - vmin:.0f} mV, period {period:.3f} s\n"
           f"  slope {fit[0] / 1000:.3f} V/s in the zoom window, noise + ripple {np.std(res):.1f} mV rms")
    print(txt)
    open(os.path.join(EV, a.tag + "_summary.txt"), "w").write(txt + "\n")

    plotstyle.apply()
    fig, (a1, a2) = plt.subplots(1, 2, figsize=(11, 3.6), gridspec_kw={"width_ratios": [2.2, 1]})
    a1.plot(t, mv / 1000, lw=0.5, color=plotstyle.GREY, label="ESP32 ADC, 10 kS/s")
    a1.plot(t[k:-k], m / 1000, color=plotstyle.KU_BLUE, label="31-sample average")
    a1.set_xlabel("time (s)"); a1.set_ylabel("RC node (V)")
    a1.set_title("DAC output (1 Hz triangle) captured at 10 kS/s")
    a1.legend(loc="upper right")
    plotstyle.measure_box(a1, f"Vpp {(vmax - vmin) / 1000:.3f} V\nperiod {period:.3f} s\nf {1 / period:.3f} Hz")
    a2.plot((tt - tt[0]) * 1000, vv, ".", ms=2, color=plotstyle.GREY, label="samples")
    a2.plot((tt - tt[0]) * 1000, np.polyval(fit, tt), color=plotstyle.ORANGE, label="linear fit")
    a2.set_xlabel("time in window (ms)"); a2.set_ylabel("mV")
    a2.set_title("20 ms zoom on the ramp")
    a2.legend(loc="lower right")
    plotstyle.measure_box(a2, f"slope {fit[0] / 1000:.2f} V/s\nresidual {np.std(res):.1f} mV rms")
    fig.tight_layout()
    fig.savefig(os.path.join(EV, a.tag + ".png"))


if __name__ == "__main__":
    main()
