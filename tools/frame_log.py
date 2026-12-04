#!/usr/bin/env python3
"""Log every telemetry frame from the Nexys USB-UART for a while, then summarise one test.

  python3 tools/frame_log.py fusion --seconds 25   # SW12 gyro-bias injection -> ACC_DISAGREE -> wheels off
  python3 tools/frame_log.py motor  --seconds 40   # hand rotation -> wheel commands (sign + enable checks)
  python3 tools/frame_log.py rcstep --seconds 15   # BTNR source changes -> DAC steps -> RC time constant

Writes docs/evidence/<test>_test.csv, <test>_test.png and <test>_test_summary.txt.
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
import serial  # noqa: E402

from telemetry_dump import BAUD, Decoder, NAMES  # noqa: E402

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
EV = os.path.join(ROOT, "docs", "evidence")


def record(port, seconds):
    s = serial.Serial(port, BAUD, timeout=0.1)
    s.reset_input_buffer()
    d, rows, t_end = Decoder(), [], time.time() + seconds
    while time.time() < t_end:
        for f in d.feed(s.read(4096)):
            f["t"] = time.time()
            rows.append(f)
    return rows


def col(rows, k, scale=1.0):
    return np.array([r[k] for r in rows], float) * scale


def fusion(rows, t):
    st2 = col(rows, "status2").astype(int)
    inj, dis = (st2 >> 8) & 1, (st2 >> 4) & 1
    roll, acc = col(rows, "roll", 1 / 128), col(rows, "acc_roll", 1 / 128)
    enb = (col(rows, "status").astype(int) >> 4) & 1
    on = np.where(np.diff(inj) == 1)[0]
    off = np.where(np.diff(inj) == -1)[0]
    rise = np.where(np.diff(dis) == 1)[0]
    fall = np.where(np.diff(dis) == -1)[0]
    lines = [f"fusion test: {len(rows)} frames over {t[-1]:.1f} s"]
    if len(on):
        i0 = on[0] + 1
        r = rise[rise >= on[0]]
        lines.append(f"  SW12 on at {t[i0]:.2f} s; max |fused roll - accel roll| while on: "
                     f"{np.max(np.abs(roll - acc)[i0:(off[0] + 1) if len(off) else None]):.1f} deg")
        if len(r):
            lines.append(f"  ACC_DISAGREE set {t[r[0] + 1] - t[i0]:.2f} s after SW12 on; "
                         f"wheel-B enable while flagged: {int(enb[r[0] + 1:].max() if len(fall) == 0 else enb[r[0] + 1:fall[0]].max())}")
        else:
            lines.append("  ACC_DISAGREE was NOT set")
    if len(off) and len(fall):
        f = fall[fall >= off[0]]
        if len(f):
            lines.append(f"  SW12 off at {t[off[0] + 1]:.2f} s; flag cleared {t[f[0] + 1] - t[off[0] + 1]:.2f} s later")
    fig, (a1, a2) = plt.subplots(2, 1, figsize=(10, 4.5), sharex=True, gridspec_kw={"height_ratios": [2, 1]})
    a1.plot(t, roll, label="fused roll"); a1.plot(t, acc, label="accelerometer roll")
    a1.set_ylabel("deg"); a1.legend(fontsize=8)
    a2.step(t, inj + 2.4, where="post", label="SW12 injection"); a2.step(t, dis + 1.2, where="post", label="ACC_DISAGREE")
    a2.step(t, enb, where="post", label="wheel B enable")
    a2.set_yticks([]); a2.legend(fontsize=7, loc="right"); a2.set_xlabel("time (s)")
    a1.set_title("Board test: SW12 injects a gyro bias, fault monitor flags it and disables the wheels", fontsize=10)
    return lines, fig


def motor(rows, t):
    st = col(rows, "status").astype(int)
    ena, enb = (st >> 3) & 1, (st >> 4) & 1
    pit, tp = col(rows, "pitch", 1 / 128), col(rows, "target_pitch", 1 / 128)
    roll, tr = col(rows, "roll", 1 / 128), col(rows, "target_roll", 1 / 128)
    ea, eb = (tp - pit + 180) % 360 - 180, (tr - roll + 180) % 360 - 180
    ca, cb = col(rows, "cmd_a"), col(rows, "cmd_b")
    lines = [f"motor test: {len(rows)} frames over {t[-1]:.1f} s; Kp switch {(int(st[-1]) >> 8) & 15}, Kd switch {(int(st[-1]) >> 12) & 15}"]
    for name, e, c, en in (("A (pitch)", ea, ca, ena), ("B (roll)", eb, cb, enb)):
        m = (en == 1) & (np.abs(e) > 2)
        if m.sum() > 5:
            agree = np.mean(np.sign(c[m]) == np.sign(e[m]))
            lines.append(f"  wheel {name}: enabled in {int(en.sum())} frames, |error| up to {np.max(np.abs(e[m])):.1f} deg, "
                         f"|cmd| up to {int(np.max(np.abs(c[m])))}; command has the sign of the error in {100 * agree:.0f} % of frames")
        else:
            lines.append(f"  wheel {name}: not enabled / not moved enough during the test")
    lines.append(f"  commands are 0 whenever the enable bit is 0: {bool(np.all(ca[ena == 0] == 0) and np.all(cb[enb == 0] == 0))}")
    fig, axs = plt.subplots(2, 1, figsize=(10, 5), sharex=True)
    for ax, e, c, n in ((axs[0], ea, ca, "pitch error / wheel A"), (axs[1], eb, cb, "roll error / wheel B")):
        ax.plot(t, e, label="target - angle (deg)")
        ax2 = ax.twinx(); ax2.plot(t, c, color="C1", label="command (-4095..4095)")
        ax.set_ylabel("deg"); ax2.set_ylabel("cmd"); ax.set_title(n, fontsize=9)
    axs[1].set_xlabel("time (s)")
    fig.suptitle("Board test: reaction-wheel commands while the cube is turned by hand", fontsize=10)
    return lines, fig


def rcstep(rows, t):
    dac, meas = col(rows, "dac"), col(rows, "dac_meas")
    lines = [f"rc step test: {len(rows)} frames"]
    fig, ax = plt.subplots(figsize=(10, 3.5))
    ax.plot(t, dac * 0.658, label="commanded x measured gain"); ax.plot(t, meas, label="XADC loop-back")
    ax.legend(fontsize=8); ax.set_xlabel("time (s)")
    return lines, fig


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("test", choices=["fusion", "motor", "rcstep"])
    ap.add_argument("--seconds", type=float, default=25)
    ap.add_argument("--port", default="/dev/ttyUSB1")
    a = ap.parse_args()
    print(f"logging {a.seconds:.0f} s ...", flush=True)
    rows = record(a.port, a.seconds)
    t = np.array([r["t"] for r in rows]); t -= t[0]
    with open(os.path.join(EV, f"{a.test}_test.csv"), "w") as f:
        f.write("host_time," + ",".join(NAMES) + "\n")
        for r in rows:
            f.write(f"{r['t']:.4f}," + ",".join(str(r[n]) for n in NAMES) + "\n")
    lines, fig = globals()[a.test](rows, t)
    fig.tight_layout(); fig.savefig(os.path.join(EV, f"{a.test}_test.png"), dpi=150)
    txt = "\n".join(lines)
    print(txt)
    open(os.path.join(EV, f"{a.test}_test_summary.txt"), "w").write(txt + "\n")


if __name__ == "__main__":
    main()
