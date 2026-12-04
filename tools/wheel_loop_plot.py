#!/usr/bin/env python3
"""Plot the closed-loop wheel simulation (sim/tb_wheel_loop.sv): cube roll, wheel speed and duty for
Kd = 0, 8, 16 per deg/s. Copies the CSVs to docs/evidence/sim/ and writes wheel_loop.png there.
Usage: bash sim/run.sh wheel; python3 tools/wheel_loop_plot.py
"""
import csv
import os
import shutil

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402

import plotstyle  # noqa: E402

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
SRC = os.path.join(ROOT, "sim", "build", "wheel")
OUT = os.path.join(ROOT, "docs", "evidence", "sim")


def main():
    plotstyle.apply()
    fig, (a1, a2, a3) = plt.subplots(3, 1, figsize=(10, 6.4), sharex=True, gridspec_kw={"height_ratios": [2.2, 1.2, 1]})
    for kd, col in ((0, plotstyle.GREY), (8, plotstyle.KU_BLUE), (16, plotstyle.ORANGE)):
        f = os.path.join(SRC, f"wheel_loop_kd{kd}.csv")
        shutil.copy(f, OUT)
        r = list(csv.DictReader(open(f)))
        t = [float(x["t_s"]) for x in r]
        a1.plot(t, [float(x["roll_deg"]) for x in r], color=col, label=f"Kd = {kd} per °/s")
        a2.plot(t, [float(x["wheel_rpm"]) for x in r], color=col)
        a3.plot(t, [100 * float(x["duty"]) for x in r], color=col, lw=1)
    a1.axhspan(-2, 2, color="#E8EEF8", zorder=0, label="±2° band")
    a1.set_ylabel("cube roll (°)"); a1.legend(loc="upper right")
    a1.set_title("Closed loop in simulation: RTL PD controller (Kp = 128/°) + cube, wheel and motor model, "
                 "start at 20°", fontsize=9.5)
    inset = a1.inset_axes([0.42, 0.35, 0.3, 0.55])
    for kd, col in ((0, plotstyle.GREY), (8, plotstyle.KU_BLUE), (16, plotstyle.ORANGE)):
        r = list(csv.DictReader(open(os.path.join(SRC, f"wheel_loop_kd{kd}.csv"))))
        inset.plot([float(x["t_s"]) for x in r], [float(x["roll_deg"]) for x in r], color=col)
    inset.set_xlim(1.2, 3.0); inset.set_ylim(-1.0, 1.0); inset.set_title("zoom: overshoot", fontsize=8)
    inset.tick_params(labelsize=7)
    a2.set_ylabel("wheel (rpm)")
    a3.set_ylabel("duty (%)"); a3.set_xlabel("time (s)")
    fig.tight_layout()
    fig.savefig(os.path.join(OUT, "wheel_loop.png"))
    print("wheel_loop.png")


if __name__ == "__main__":
    main()
