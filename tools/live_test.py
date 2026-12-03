#!/usr/bin/env python3
"""Live hardware test: LDR cover (SUN/ECLIPSE hysteresis) and BTND/BTNL fault injection.

While it runs (default 60 s): cover the LDR a few times (a few seconds each), then press
BTND once and BTNL once. Logs every frame from the Nexys USB-UART and the ESP32's
per-frame counters, then writes
  docs/evidence/live_test.csv, ldr_cover.png,
  ldr_cover_summary.txt          (state transitions, thresholds, chatter check)
  button_injection_summary.txt   (injected vs. rejected frames, resync)
Usage: python3 tools/live_test.py [--seconds 60]
"""
import argparse
import os
import threading
import time

import matplotlib
matplotlib.use("Agg")
import sys as _sys, os as _os
_sys.path.insert(0, _os.path.dirname(_os.path.abspath(__file__)))
import plotstyle  # noqa: E402
plotstyle.apply()
import matplotlib.pyplot as plt  # noqa: E402
import serial  # noqa: E402

from telemetry_dump import BAUD, Decoder  # noqa: E402

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
EV = os.path.join(ROOT, "docs", "evidence")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--seconds", type=float, default=60)
    ap.add_argument("--esp", default="/dev/ttyACM0")
    ap.add_argument("--fpga", default="/dev/ttyUSB1")
    a = ap.parse_args()
    fr, es, stop = [], [], threading.Event()

    def fpga():
        s = serial.Serial(a.fpga, BAUD, timeout=0.1)
        d, t_end = Decoder(), time.time() + a.seconds
        while time.time() < t_end:
            for f in d.feed(s.read(4096)):
                fr.append((time.time(), f["frame_count"] & 0xFFFF, f["light"], f["light_raw"],
                           (f["status2"] >> 2) & 1, f["inj_count"] & 0xFF, (f["inj_count"] >> 8) & 0xFF))

    def esp():
        s = serial.Serial(a.esp, 115200, timeout=0.2)
        s.reset_input_buffer()
        s.write(b"L")
        buf, t_end = b"", time.time() + a.seconds
        while time.time() < t_end:
            buf += s.read(4096)
            *lines, buf = buf.split(b"\n")
            for ln in lines:
                p = ln.strip().split(b",")
                if len(p) == 7 and p[0] == b"F":
                    es.append((time.time(), *map(int, p[1:])))
        s.write(b"L")

    th = [threading.Thread(target=fpga), threading.Thread(target=esp)]
    for t in th:
        t.start()
    print(f"logging {a.seconds:.0f} s: cover the LDR a few times, then press BTND once and BTNL once")
    for t in th:
        t.join()

    with open(os.path.join(EV, "live_test.csv"), "w") as f:
        f.write("host_time,frame_count,light,light_raw,sun,inj_crc,inj_sync\n")
        for r in fr:
            f.write(",".join(str(x) for x in r) + "\n")
    t0 = fr[0][0]
    t = [r[0] - t0 for r in fr]
    light = [r[2] for r in fr]
    sun = [r[4] for r in fr]
    trans = [(t[i], "SUN" if sun[i] else "ECLIPSE", light[i]) for i in range(1, len(sun)) if sun[i] != sun[i - 1]]
    # chatter: transitions closer than 0.5 s apart
    fast = sum(1 for i in range(1, len(trans)) if trans[i][0] - trans[i - 1][0] < 0.5)
    raw_cross = sum(1 for i in range(1, len(fr)) if (fr[i][3] > 500) != (fr[i - 1][3] > 500))
    txt = (f"LDR cover test, {t[-1]:.0f} s, {len(fr)} frames: {len(trans)} state transitions "
           f"({', '.join(f'{x[1]} at {x[0]:.1f} s (light {x[2]})' for x in trans)}); "
           f"transitions < 0.5 s apart: {fast}; light range {min(light)}..{max(light)}; "
           f"raw sample crossed 500 {raw_cross} times (single-threshold comparison)")
    print(txt)
    open(os.path.join(EV, "ldr_cover_summary.txt"), "w").write(txt + "\n")
    fig, (a1, a2) = plt.subplots(2, 1, figsize=(10, 4), sharex=True, gridspec_kw={"height_ratios": [2, 1]})
    a1.plot(t, [r[3] for r in fr], lw=0.6, color="0.6", label="light_raw")
    a1.plot(t, light, lw=1.3, label="light (moving average)")
    a1.axhline(500, color="C3", ls="--", lw=1, label="T_HI 500")
    a1.axhline(250, color="C0", ls="--", lw=1, label="T_LO 250")
    a1.set_ylabel("XADC code"); a1.legend(fontsize=8, ncol=4)
    a2.step(t, sun, where="post", color="C2")
    a2.set_yticks([0, 1]); a2.set_yticklabels(["ECLIPSE", "SUN"]); a2.set_xlabel("time (s)")
    a1.set_title("LDR covered by hand: SUN/ECLIPSE hysteresis FSM on the board", fontsize=10)
    fig.tight_layout(); fig.savefig(os.path.join(EV, "ldr_cover.png"), dpi=150)

    if es:
        d_crc = es[-1][4] - es[0][4]
        d_hdr = es[-1][5] - es[0][5]
        d_lost = es[-1][6] - es[0][6]
        inj_c = fr[-1][5] - fr[0][5]
        inj_s = fr[-1][6] - fr[0][6]
        bt = (f"board injection: FPGA injected {inj_c} CRC fault(s) (BTND) and {inj_s} sync fault(s) (BTNL); "
              f"ESP32 counted +{d_crc} CRC errors, +{d_hdr} header errors, +{d_lost} lost frames, "
              f"and kept receiving ({len(es)} good frames in the test)")
        print(bt)
        open(os.path.join(EV, "button_injection_summary.txt"), "w").write(bt + "\n")


if __name__ == "__main__":
    main()
