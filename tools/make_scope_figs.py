#!/usr/bin/env python3
"""Oscilloscope-style views of the ADC captures and the wiring diagram.

An oscilloscope is a sampled ADC plus a display. We have two independent ADCs on the
DAC output (ESP32 ADC at 1 kHz on Nano A0, FPGA XADC loop-back on VAUX10) and the
on-chip logic analyzer (ILA, 25 MS/s digital). This script draws them like a scope
screen (graticule, V/div, time/div, automatic measurements).
    python3 tools/make_scope_figs.py
Writes docs/evidence/scope_adc_triangle.png, scope_ila_pwm.png and docs/final/fig/wiring.png.
"""
import csv
import os

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402
import numpy as np  # noqa: E402
from matplotlib.patches import FancyBboxPatch  # noqa: E402

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
EV = os.path.join(ROOT, "docs", "evidence")
FIG = os.path.join(ROOT, "docs", "final", "fig")
BG, GRID, CH1, CH2, TXT = "#0b1a10", "#2f4f3a", "#f5e663", "#5fd3f3", "#d6f5df"


def screen(ax, tdiv, vdiv, ndiv_x=10, ndiv_y=8, y0=0.0):
    ax.set_facecolor(BG)
    ax.set_xlim(0, tdiv * ndiv_x)
    ax.set_ylim(y0, y0 + vdiv * ndiv_y)
    ax.set_xticks(np.arange(0, tdiv * ndiv_x + 1e-12, tdiv))
    ax.set_yticks(np.arange(y0, y0 + vdiv * ndiv_y + 1e-12, vdiv))
    ax.grid(color=GRID, lw=0.8)
    ax.tick_params(colors="#666", labelsize=7)
    for s in ax.spines.values():
        s.set_color("#444")


def median_filter(x, k=10):
    return np.array([np.median(x[max(0, i - k):i + k + 1]) for i in range(len(x))])


def adc_scope():
    rows = list(csv.DictReader(open(os.path.join(EV, "esp32_scope_triangle.csv"))))
    t = (np.array([float(r["micros"]) for r in rows]) - float(rows[0]["micros"])) / 1e6
    v = np.array([float(r["millivolts"]) for r in rows]) / 1000
    vm = median_filter(v)
    lb = list(csv.DictReader(open(os.path.join(EV, "loopback_triangle.csv"))))
    tl = np.array([float(r["host_time"]) for r in lb]); tl -= tl[0]
    vl = np.array([float(r["dac_meas"]) for r in lb]) / 4096.0       # XADC code -> V (1 V full scale)
    # align the XADC trace to the ESP32 trace by its first rising mean-crossing
    def first_rise(tt, yy):
        m = yy.mean()
        i = np.where((yy[:-1] < m) & (yy[1:] >= m))[0]
        return tt[i[0]] if len(i) else 0.0
    shift = first_rise(t, vm) - first_rise(tl, vl)
    fig, ax = plt.subplots(figsize=(10, 5.2), facecolor="#1c1c1c")
    screen(ax, 0.5, 0.1)
    ax.plot(t, vm, color=CH1, lw=1.4, label="CH1  ESP32 ADC on RC node (Nano A0), 1 kS/s")
    sel = (tl + shift >= 0) & (tl + shift <= 5)
    ax.plot(tl[sel] + shift, vl[sel], color=CH2, lw=1.2, alpha=.9, label="CH2  FPGA XADC loop-back (VAUX10), 50 S/s")
    z = np.where((vm[:-1] < vm.mean()) & (vm[1:] >= vm.mean()))[0]
    zt = t[z]
    zt = zt[np.concatenate(([True], np.diff(zt) > 0.2))]
    per = np.median(np.diff(zt)) if len(zt) > 1 else float("nan")
    meas = (f"CH1  Vmax {vm.max():.3f} V   Vmin {vm.min():.3f} V   Vpp {vm.max() - vm.min():.3f} V\n"
            f"     period {per:.3f} s   f {1 / per:.3f} Hz   (DAC: 1 Hz triangle, 1.024 s)\n"
            f"CH2  Vmax {vl.max():.3f} V   Vmin {vl.min():.3f} V   Vpp {vl.max() - vl.min():.3f} V")
    ax.text(0.01, 0.985, meas, transform=ax.transAxes, va="top", ha="left", family="monospace", fontsize=8,
            color=TXT, bbox=dict(fc="#000000aa", ec="#333"))
    ax.text(0.99, 0.015, "CH1/CH2 100 mV/div    500 ms/div    trigger: none (roll mode)", transform=ax.transAxes,
            ha="right", va="bottom", family="monospace", fontsize=8, color=TXT)
    ax.legend(loc="upper right", fontsize=8, facecolor="#000000", labelcolor=TXT, edgecolor="#333")
    ax.set_xlabel("time (s)", color="#aaa"); ax.set_ylabel("V", color="#aaa")
    ax.set_title("ADC-based oscilloscope view of the DAC output (1 Hz triangle): two independent ADCs",
                 color="#ddd", fontsize=10)
    fig.tight_layout()
    fig.savefig(os.path.join(EV, "scope_adc_triangle.png"), dpi=160, facecolor=fig.get_facecolor())
    plt.close(fig)
    return f"ADC scope: CH1 Vpp {vm.max() - vm.min():.3f} V, period {per:.3f} s; CH2 Vpp {vl.max() - vl.min():.3f} V"


def ila_scope():
    rows = list(csv.reader(open(os.path.join(EV, "ila", "da2.csv"))))
    head, data = rows[0], [r for r in rows[2:] if r]
    ip = next(i for i, h in enumerate(head) if "dac_led" in h or "dac_pwm" in h)
    isy = next(i for i, h in enumerate(head) if "sync_n" in h)
    isc = next(i for i, h in enumerate(head) if "sclk" in h)
    pwm = np.array([int(r[ip], 16) for r in data]) * 3.3
    sy = np.array([int(r[isy], 16) for r in data]) * 3.3
    sc = np.array([int(r[isc], 16) for r in data]) * 3.3
    t = np.arange(len(pwm)) * 40e-9
    rises = np.where((pwm[:-1] == 0) & (pwm[1:] > 0))[0]
    per = np.median(np.diff(rises)) * 40e-9
    hi = np.mean([np.sum(pwm[rises[i]:rises[i + 1]] > 0) / (rises[i + 1] - rises[i]) for i in range(len(rises) - 1)])
    fig, (a1, a2) = plt.subplots(1, 2, figsize=(11, 4), facecolor="#1c1c1c")
    screen(a1, 50e-6, 1.0, y0=-1)
    a1.step(t, pwm, where="post", color=CH1, lw=1.2)
    a1.set_xlim(0, 500e-6)
    a1.text(0.02, 0.97, f"PWM (JB1)   period {per * 1e6:.2f} µs   f {1 / per / 1e3:.2f} kHz   duty {100 * hi:.1f} %",
            transform=a1.transAxes, va="top", family="monospace", fontsize=8, color=TXT, bbox=dict(fc="#000000aa", ec="#333"))
    a1.text(0.98, 0.02, "1 V/div   50 µs/div", transform=a1.transAxes, ha="right", va="bottom", family="monospace", fontsize=8, color=TXT)
    a1.set_title("PWM DAC pin, sampled on-chip at 25 MS/s (ILA)", color="#ddd", fontsize=9)
    f0 = np.where((sy[:-1] > 0) & (sy[1:] == 0))[0][0]
    w = slice(max(0, f0 - 15), f0 + 85)
    tt = (np.arange(w.stop - w.start)) * 40e-9
    screen(a2, 0.4e-6, 1.0, y0=-1)
    a2.step(tt, sy[w] + 3.6, where="post", color=CH1, lw=1.2, label="SYNC")
    a2.step(tt, sc[w], where="post", color=CH2, lw=1.2, label="SCLK")
    a2.set_ylim(-1, 7.5)
    a2.legend(loc="upper right", fontsize=7, facecolor="#000", labelcolor=TXT)
    a2.text(0.98, 0.02, "2 V/div (offset)   400 ns/div", transform=a2.transAxes, ha="right", va="bottom", family="monospace", fontsize=8, color=TXT)
    a2.set_title("Pmod DA2 SYNC / SCLK on JC (ILA): 16 clocks, 160 ns", color="#ddd", fontsize=9)
    fig.tight_layout()
    fig.savefig(os.path.join(EV, "scope_ila_pwm.png"), dpi=160, facecolor=fig.get_facecolor())
    plt.close(fig)
    return f"ILA scope: PWM period {per * 1e6:.2f} us"


def box(ax, x, y, w, h, title, lines, fc):
    ax.add_patch(FancyBboxPatch((x, y), w, h, boxstyle="round,pad=0.02,rounding_size=0.1", fc=fc, ec="#333", lw=1.2))
    ax.text(x + w / 2, y + h - 0.22, title, ha="center", va="top", fontsize=9.5, fontweight="bold")
    for i, l in enumerate(lines):
        ax.text(x + 0.12, y + h - 0.6 - i * 0.33, l, ha="left", va="top", fontsize=7.6, family="monospace")


def wire(ax, x0, y0, x1, y1, col, label=None, lx=None, ly=None):
    ax.plot([x0, x1], [y0, y1], color=col, lw=2)
    if label:
        ax.text(lx if lx is not None else (x0 + x1) / 2, ly if ly is not None else (y0 + y1) / 2 + 0.08, label,
                fontsize=7, ha="center", color=col, fontweight="bold")


def wiring():
    fig, ax = plt.subplots(figsize=(13, 7.2))
    ax.set_xlim(0, 13); ax.set_ylim(0, 7.35); ax.axis("off")
    box(ax, 0.2, 2.0, 3.0, 4.9, "Nexys A7-100T", [
        "JA1  C17  UART TX", "JA2  D18  I2C SDA", "JA3  E18  I2C SCL", "JA4  G17  latency strobe",
        "JA5/6     GND / 3V3", "JB1  D14  PWM DAC", "JB2  F16  PWM -> LED", "JC1-4     Pmod DA2 (opt.)",
        "XA1 A13/A14  VAUX3 LDR", "XA2 A15/A16  VAUX10 loop", "USB-UART  telemetry copy", "BTNR/BTND/BTNL, SW0-15"], "#dbe9f6")
    box(ax, 4.2, 4.6, 3.2, 2.3, "Sensor breadboard (vertical)", [
        "MPU6500  I2C 0x68", "QMC5883P I2C 0x2C", "LDR + 15k / 10k divider", "(4.7-10k pull-ups on module)"], "#fbeed5")
    box(ax, 4.2, 1.9, 3.2, 2.3, "DAC filter + loop-back", [
        "JB1 - R chain - node N", "N - R - GND, C across", "N -> XA2 (VAUX10)", "N -> Nano A0, LED on JB2"], "#fbeed5")
    box(ax, 8.4, 3.8, 2.4, 3.1, "Arduino Nano ESP32", [
        "D0  UART RX", "D2  strobe IRQ", "D3  debug out", "A0  ADC scope", "D9/D8  wheel A", "D4/D5  wheel B",
        "USB-C  power + log"], "#e6f4e1")
    box(ax, 8.4, 0.5, 2.4, 2.6, "L9110S driver", ["A-IA A-IB  <- D9 D8", "B-IA B-IB  <- D4 D5", "VCC <- 5 V module",
                                                  "GND common"], "#f6dede")
    box(ax, 11.3, 4.4, 1.5, 2.0, "Wi-Fi", ["MQTT broker", "(laptop)", "browser"], "#eee6f6")
    box(ax, 11.3, 0.5, 1.5, 2.6, "Wheels", ["motor A", "(yaw)", "motor B", "(roll)", "5 V module"], "#f6dede")
    wire(ax, 3.2, 6.05, 4.2, 6.05, "#2a7", "SDA/SCL", 3.7, 6.13)
    wire(ax, 3.2, 3.15, 4.2, 5.0, "#c70", "VAUX3", 3.55, 4.25)
    wire(ax, 3.2, 3.8, 4.2, 3.6, "#d33", "JB1 PWM", 3.7, 3.75)
    wire(ax, 3.2, 2.85, 4.2, 2.5, "#36c", "VAUX10", 3.7, 2.45)
    ax.plot([3.2, 3.6, 8.0, 8.4], [6.55, 7.05, 7.05, 6.55], color="#000", lw=2)
    ax.text(5.8, 7.1, "JA1 -> D0 (UART 115200)", fontsize=7, ha="center", fontweight="bold")
    ax.plot([3.2, 3.7, 7.9, 8.4], [5.25, 4.4, 4.4, 5.6], color="#888", lw=2)
    ax.text(5.8, 4.25, "JA4 -> D2 (latency strobe)", fontsize=7, ha="center", color="#888", fontweight="bold")
    wire(ax, 7.4, 2.6, 8.4, 4.7, "#36c", "N -> A0", 7.9, 3.45)
    wire(ax, 9.6, 3.8, 9.6, 3.1, "#d33", "4 PWM", 10.0, 3.4)
    wire(ax, 10.8, 1.8, 11.3, 1.8, "#d33")
    wire(ax, 10.8, 5.4, 11.3, 5.4, "#73a", "Wi-Fi", 11.05, 5.5)
    ax.text(6.5, 0.15, "All logic 3.3 V, all grounds common. Motor power only from the separate 5 V module "
            "(never from the Nexys or the Nano); XADC inputs stay below 1.0 V.", ha="center", fontsize=8.5, style="italic")
    ax.set_title("System wiring (pin-level)", fontsize=11)
    fig.tight_layout()
    fig.savefig(os.path.join(FIG, "wiring.png"), dpi=170)
    plt.close(fig)
    return "wiring.png"


if __name__ == "__main__":
    for f in (adc_scope, ila_scope, wiring):
        print(f())
