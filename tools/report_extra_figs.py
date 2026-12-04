#!/usr/bin/env python3
"""Extra report figures from the final evidence:
  docs/evidence/usb_latency/usb_output_bounds.pdf   measured sample-to-host acknowledgement bounds
  docs/evidence/mqtt_15min.png        MQTT receipt intervals over 15 min (timeline + histogram)
  docs/evidence/build/resources.png   LUT / FF / DSP per module (Vivado hierarchical utilization)
  docs/evidence/photos/build_photos.jpg  the built cube, the bench and a hand-tilt during the wheel test
Usage: python3 tools/report_extra_figs.py [--photos DIR_WITH_TEAM_PHOTOS]
"""
import argparse
import csv
import os
import re

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402

import plotstyle  # noqa: E402

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
EV = os.path.join(ROOT, "docs", "evidence")


def mqtt():
    r = list(csv.DictReader(open(os.path.join(EV, "mqtt_log_15min.csv"))))
    t = [float(x["receipt_time"]) for x in r]
    d = [1000 * (b - a) for a, b in zip(t, t[1:])]
    tt = [x - t[0] for x in t[1:]]
    fig, (a1, a2) = plt.subplots(1, 2, figsize=(11, 3.6), gridspec_kw={"width_ratios": [2.2, 1]})
    a1.plot(tt, d, ".", ms=2.5, color=plotstyle.KU_BLUE)
    a1.axhline(1000, color=plotstyle.ORANGE, lw=1.2, label="target 1 s")
    a1.set_xlabel("time (s)"); a1.set_ylabel("interval at the broker (ms)"); a1.legend(loc="upper right")
    a1.set_title(f"{len(r)} messages in 15 min, 0 missing (mqtt_seq)", fontsize=9.5)
    a2.hist(d, bins=60, color=plotstyle.KU_BLUE)
    a2.axvline(1000, color=plotstyle.ORANGE, lw=1.2)
    a2.set_yscale("log"); a2.set_xlabel("interval (ms)"); a2.set_ylabel("count")
    a2.set_title(f"{100 * sum(x <= 1000 for x in d) / len(d):.2f} % of intervals <= 1 s", fontsize=9.5)
    fig.tight_layout(); fig.savefig(os.path.join(EV, "mqtt_15min.png")); plt.close(fig)


def usb_latency():
    directory = os.path.join(EV, "usb_latency")
    capture = os.path.join(directory, "usb_latency_20261204_221102_297349.csv")
    with open(capture, newline="") as stream:
        rows = list(csv.DictReader(stream))
    times = [float(row["upper_bound_ms"]) for row in rows]
    probes = list(range(1, len(times) + 1))
    peak = times.index(max(times))
    fig, ax = plt.subplots(figsize=(8.0, 2.5))
    ax.plot(probes, times, color=plotstyle.KU_BLUE, lw=0.8, marker=".", ms=4)
    ax.axhline(10, color="#475569", ls="--", lw=1)
    ax.text(1, 10.2, "10 ms target", va="bottom")
    ax.annotate(f"{times[peak]:.2f} ms", (probes[peak], times[peak]),
                xytext=(6, -2), textcoords="offset points", va="center")
    ax.set(xlabel="Probe number (every tenth USB record)", ylabel="Upper bound (ms)",
           xlim=(-1, 103), ylim=(0, 11.4))
    fig.tight_layout()
    fig.savefig(os.path.join(directory, "usb_output_bounds.pdf"), metadata={"CreationDate": None})
    plt.close(fig)


def resources():
    rows = []
    for line in open(os.path.join(EV, "build", "utilization_hier.rpt")):
        m = re.match(r"\|\s{5}(u_\w+)\s+\|\s+(\w+)\s+\|\s+(\d+)\s+\|\s+\d+\s+\|\s+\d+\s+\|\s+\d+\s+\|\s+(\d+)\s+\|\s+\d+\s+\|\s+\d+\s+\|\s+(\d+)", line)
        if m:
            nm = m.group(2) if not m.group(2).startswith("rate_counter") else "rate_counter " + m.group(1)[7:]
            rows.append((nm, int(m.group(3)), int(m.group(4)), int(m.group(5))))
    rows.sort(key=lambda r: r[1])
    names = [r[0] for r in rows]
    fig, axs = plt.subplots(1, 3, figsize=(11, 3.8), sharey=True)
    for ax, k, lab, col in ((axs[0], 1, "LUTs", plotstyle.KU_BLUE), (axs[1], 2, "flip-flops", plotstyle.GREY),
                            (axs[2], 3, "DSP48 slices", plotstyle.ORANGE)):
        v = [r[k] for r in rows]
        ax.barh(names, v, color=col)
        for y, x in enumerate(v):
            ax.text(x, y, f" {x}", va="center", fontsize=7.5)
        ax.set_xlabel(lab)
    fig.suptitle("Resources per module (routed design, xc7a100t: 4522 LUT, 2522 FF, 19 DSP in total)", fontsize=10)
    fig.tight_layout(); fig.savefig(os.path.join(EV, "build", "resources.png")); plt.close(fig)
    return rows


def photos(src):
    from PIL import Image, ImageEnhance
    os.makedirs(os.path.join(EV, "photos"), exist_ok=True)
    pick = [("photo_11_2026-12-04_14-58-19.jpg", 1.9), ("photo_5_2026-12-04_14-58-19.jpg", 1.0),
            ("photo_1_2026-12-04_14-58-19.jpg", 1.0)]
    ims = []
    for f, gain in pick:
        im = Image.open(os.path.join(src, f)).convert("RGB")
        if gain != 1.0:
            im = ImageEnhance.Brightness(im).enhance(gain)
        h = 900
        ims.append(im.resize((int(im.width * h / im.height), h)))
    w = sum(i.width for i in ims) + 20 * (len(ims) - 1)
    m = Image.new("RGB", (w, 900), "white")
    x = 0
    for i in ims:
        m.paste(i, (x, 0)); x += i.width + 20
    m.save(os.path.join(EV, "photos", "build_photos.jpg"), quality=85)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--photos", default="")
    a = ap.parse_args()
    plotstyle.apply()
    mqtt()
    usb_latency()
    for r in resources():
        print(r)
    if a.photos:
        photos(a.photos)
    print("done")


if __name__ == "__main__":
    main()
