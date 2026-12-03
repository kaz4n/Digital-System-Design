#!/usr/bin/env python3
"""Two independent ADCs on the DAC RC node, drawn like a two-channel scope screen:
  CH1  ESP32 ADC burst, 10 kS/s       (docs/evidence/esp32_burst.csv,     tools/esp32_burst.py)
  CH2  FPGA XADC loop-back, 100 S/s   (docs/evidence/loopback_triangle.csv, tools/loopback_test.py)
Writes docs/evidence/scope_adc_triangle.png
"""
import csv
import os

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402
import numpy as np  # noqa: E402

import plotstyle  # noqa: E402

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
EV = os.path.join(ROOT, "docs", "evidence")


def first_rise(t, y):
    m = (y.max() + y.min()) / 2
    i = np.where((y[:-1] < m) & (y[1:] >= m))[0]
    return t[i[0]] if len(i) else 0.0


def main():
    plotstyle.apply()
    rows = [r for r in csv.reader(open(os.path.join(EV, "esp32_burst.csv"))) if r and not r[0].startswith("#")][1:]
    t1 = np.array([float(r[0]) for r in rows]); v1 = np.array([float(r[1]) for r in rows]) / 1000
    v1s = np.convolve(v1, np.ones(31) / 31, mode="same")
    lb = list(csv.DictReader(open(os.path.join(EV, "loopback_triangle.csv"))))
    fc = np.unwrap(np.array([float(r["frame_count"]) for r in lb]), period=65536)
    t2 = (fc - fc[0]) * 0.01            # frames are exactly 10 ms apart (100 Hz); host USB timestamps are bunched
    v2 = np.array([float(r["dac_meas"]) for r in lb]) / 4096.0
    sh = first_rise(t1[15:-15], v1s[15:-15]) - first_rise(t2, v2)
    t2 = t2 + sh
    sel = (t2 >= 0) & (t2 <= t1[-1])
    fig, ax = plt.subplots(figsize=(11, 4))
    ax.plot(t1, v1, color="#C9C9C9", lw=0.5, label="CH1 raw: ESP32 ADC, 10 kS/s")
    ax.plot(t1[15:-15], v1s[15:-15], color=plotstyle.KU_BLUE, lw=1.6, label="CH1 averaged (3 ms)")
    ax.plot(t2[sel], v2[sel], "o-", ms=3, lw=1, color=plotstyle.ORANGE, label="CH2: FPGA XADC loop-back, 100 S/s")
    ax.set_xlabel("time (s)"); ax.set_ylabel("RC node (V)")
    ax.set_ylim(-0.02, 0.85)
    ax.set_title("DAC output (1 Hz triangle) seen by two independent ADCs")
    ax.legend(loc="upper right", ncol=3)
    plotstyle.measure_box(ax, f"CH1  Vmax {v1s[15:-15].max():.3f} V  Vmin {v1s[15:-15].min():.3f} V\n"
                              f"CH2  Vmax {v2.max():.3f} V  Vmin {v2.min():.3f} V\n"
                              f"scale 0.1 V/div, 0.1 s/div")
    ax.set_xticks(np.arange(0, t1[-1] + 1e-9, 0.1)); ax.set_yticks(np.arange(0, 0.85, 0.1))
    fig.tight_layout()
    fig.savefig(os.path.join(EV, "scope_adc_triangle.png"))
    print("scope_adc_triangle.png")


if __name__ == "__main__":
    main()
