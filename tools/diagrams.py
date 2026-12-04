#!/usr/bin/env python3
"""Block diagrams in a flat technical style (square boxes, thin borders, KU blue for our
design, grey for bought parts, dashed for optional parts, small labelled arrows):
    docs/final/fig/architecture.png    system block diagram + partitioning
    docs/final/fig/fpga_pipeline.png   FPGA data path with rates, formats and handshakes
    docs/final/fig/wiring.png          pin-level wiring
Usage: python3 tools/diagrams.py
"""
import os

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402
from matplotlib.patches import FancyArrowPatch, Rectangle  # noqa: E402

plt.rcParams["font.family"] = "DejaVu Sans"
for f in ("Arial", "Liberation Sans"):
    from matplotlib import font_manager
    if any(f in x.name for x in font_manager.fontManager.ttflist):
        plt.rcParams["font.family"] = f
        break

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
FIG = os.path.join(ROOT, "docs", "final", "fig")
BLUE, BLUE_FILL, GREY, GREY_FILL, LINE, TXT = "#0047BA", "#E8EEF8", "#7F7F7F", "#F2F2F2", "#595959", "#1A1A1A"
NOTE_FILL, NOTE_EDGE = "#FFF4D6", "#C9A227"


class D:
    def __init__(self, w, h):
        self.fig, self.ax = plt.subplots(figsize=(w, h))
        self.ax.set_xlim(0, w); self.ax.set_ylim(0, h); self.ax.axis("off")
        self.ax.set_aspect("equal")

    def box(self, x, y, w, h, title, sub="", kind="ours", fs=8.5, align="center"):
        ec, fc, ls, lw = {"ours": (BLUE, BLUE_FILL, "-", 1.3), "ext": (GREY, GREY_FILL, "-", 1.0),
                          "opt": (GREY, "white", (0, (4, 3)), 1.0), "white": (LINE, "white", "-", 1.0),
                          "note": (NOTE_EDGE, NOTE_FILL, "-", 1.0)}[kind]
        self.ax.add_patch(Rectangle((x, y), w, h, fc=fc, ec=ec, lw=lw, ls=ls, zorder=2))
        cx = x + w / 2 if align == "center" else x + 0.1
        ha = "center" if align == "center" else "left"
        if sub:
            self.ax.text(cx, y + h / 2 + 0.03, title, ha=ha, va="bottom", fontsize=fs, fontweight="bold", color=TXT, zorder=3)
            self.ax.text(cx, y + h / 2 - 0.03, sub, ha=ha, va="top", fontsize=fs - 1.3, color=TXT, zorder=3, linespacing=1.15)
        else:
            self.ax.text(cx, y + h / 2, title, ha=ha, va="center", fontsize=fs, fontweight="bold", color=TXT, zorder=3)
        return (x, y, w, h)

    def frame(self, x, y, w, h, title, color=LINE, fs=9):
        self.ax.add_patch(Rectangle((x, y), w, h, fc="none", ec=color, lw=1.2, zorder=1))
        self.ax.text(x + 0.08, y + h - 0.08, title, ha="left", va="top", fontsize=fs, fontweight="bold", color=color, zorder=3)

    def arrow(self, pts, label="", lpos=None, dashed=False, color=LINE, fs=7.2, both=False, lha="center", lcol=None):
        xs, ys = zip(*pts)
        ls = (0, (4, 3)) if dashed else "-"
        self.ax.plot(xs[:-1] + (xs[-1],), ys[:-1] + (ys[-1],), color=color, lw=1.0, ls=ls, zorder=1.5,
                     solid_capstyle="butt")
        self.ax.add_patch(FancyArrowPatch(pts[-2], pts[-1], arrowstyle="-|>", mutation_scale=9, color=color, lw=0,
                                          zorder=2.5, shrinkA=0, shrinkB=0))
        if both:
            self.ax.add_patch(FancyArrowPatch(pts[1], pts[0], arrowstyle="-|>", mutation_scale=9, color=color, lw=0,
                                              zorder=2.5, shrinkA=0, shrinkB=0))
        if label:
            lx, ly = lpos if lpos else ((pts[0][0] + pts[1][0]) / 2, (pts[0][1] + pts[1][1]) / 2 + 0.07)
            self.ax.text(lx, ly, label, ha=lha, va="bottom", fontsize=fs, color=lcol or "#404040", zorder=3,
                         linespacing=1.1)

    def text(self, x, y, s, fs=7.5, color="#404040", ha="left", va="center", **k):
        self.ax.text(x, y, s, fontsize=fs, color=color, ha=ha, va=va, zorder=3, **k)

    def legend(self, x, y):
        self.ax.add_patch(Rectangle((x, y - 0.07), 0.3, 0.16, fc=BLUE_FILL, ec=BLUE, lw=1.2))
        self.text(x + 0.38, y, "our RTL / firmware")
        self.ax.add_patch(Rectangle((x + 1.85, y - 0.07), 0.3, 0.16, fc=GREY_FILL, ec=GREY))
        self.text(x + 2.23, y, "bought part / host")
        self.ax.add_patch(Rectangle((x + 3.75, y - 0.07), 0.3, 0.16, fc="white", ec=GREY, ls=(0, (4, 3))))
        self.text(x + 4.13, y, "optional (not fitted on our board)")

    def save(self, name):
        self.fig.tight_layout(pad=0.1)
        self.fig.savefig(os.path.join(FIG, name), dpi=200)
        plt.close(self.fig)


def architecture():
    d = D(13.3, 6.6)
    # external parts
    d.box(0.2, 5.0, 1.65, 0.62, "MPU6500 IMU", "I²C 0x68, ±2 g, ±250 °/s", "ext", fs=8.2)
    d.box(0.2, 4.15, 1.65, 0.62, "QMC5883P", "magnetometer, I²C 0x2C", "ext", fs=8.2)
    d.box(0.2, 2.75, 1.65, 0.62, "LDR sun sensor", "divider, 0…1 V", "ext", fs=8.2)
    d.box(0.2, 1.35, 1.65, 0.75, "RC filter + LED", "PWM → 0…0.66 V node", "ext", fs=8.2)
    # FPGA frame
    d.frame(2.45, 0.75, 6.65, 5.45, "Nexys A7-100T FPGA  ·  one 25 MHz clock, clock enables only", BLUE)
    d.box(2.6, 4.6, 1.85, 0.8, "I²C controller", "sensor_reader, 500 Hz\n390 kHz, NACK → fault", "ours")
    d.box(4.75, 4.6, 1.95, 0.8, "Attitude filter", "CORDIC + complementary\nQ16.16 → Q9.7", "ours")
    d.box(7.0, 4.6, 1.85, 0.8, "PD controller", "cmd_a (pitch), cmd_b (roll)\nsat. ±4095", "ours")
    d.box(2.6, 2.7, 1.85, 0.8, "XADC sequencer", "VAUX3 + VAUX10\n1 kHz sample_valid", "ours")
    d.box(4.75, 2.7, 1.95, 0.8, "Filter + FSMs", "16-tap moving average\nSUN/ECLIPSE, tilt alarm", "ours")
    d.box(7.0, 3.65, 1.85, 0.62, "Fault monitor", "5 flags → wheels off", "ours")
    d.box(2.6, 1.0, 1.85, 0.95, "DAC", "source mux (BTNR)\nPWM 6.1 kHz (JB1)", "ours")
    d.box(4.75, 1.0, 1.95, 0.95, "Pmod DA2 driver", "SPI 6.25 MHz on JC\n(verified, no Pmod)", "opt")
    d.box(7.0, 1.75, 1.85, 1.05, "Telemetry framer", "66 B, 100 Hz, CRC-8\nBTND/BTNL inject\nUART 460800", "ours")
    # ESP32 frame
    d.frame(9.45, 0.75, 2.45, 5.45, "Nano ESP32", "#2E7D32")
    d.box(9.7, 4.55, 2.05, 0.9, "UART task", "parser, CRC-8, re-sync,\ncounters, latency IRQ", "ours")
    d.box(9.7, 3.45, 2.05, 0.75, "MQTT client", "JSON 2 Hz, back-off", "ours")
    d.box(9.7, 2.3, 2.05, 0.8, "Web dashboard", "live data + orbit view", "ours")
    d.box(9.7, 1.0, 2.05, 0.95, "Motor PWM", "20 kHz, 45–70 %\n200 ms watchdog", "ours")
    # host / actuators
    d.box(12.25, 3.45, 0.98, 0.75, "Mosquitto", "laptop", "ext", fs=7.8)
    d.box(12.25, 2.3, 0.98, 0.8, "Browser", "", "ext", fs=7.8)
    d.box(12.25, 1.0, 0.98, 0.95, "L9110S", "+ 2 wheels\n5 V module", "ext", fs=7.8)
    # sensors -> FPGA
    d.arrow([(1.85, 5.31), (2.6, 5.15)], "SDA/SCL", (2.12, 5.36), fs=6.8)
    d.arrow([(1.85, 4.46), (2.6, 4.85)])
    d.arrow([(1.85, 3.06), (2.6, 3.06)], "VAUX3", (2.12, 3.1), fs=6.8)
    d.arrow([(1.85, 1.85), (2.3, 1.85), (2.3, 2.85), (2.6, 2.85)])
    d.text(2.2, 2.35, "VAUX10", fs=6.8, rotation=90, ha="center")
    d.arrow([(2.6, 1.3), (1.85, 1.3)], "JB1", (2.12, 1.34), fs=6.8)
    # inside the FPGA
    d.arrow([(4.45, 5.0), (4.75, 5.0)])
    d.arrow([(6.7, 5.0), (7.0, 5.0)])
    d.arrow([(4.45, 3.1), (4.75, 3.1)])
    d.arrow([(5.72, 4.6), (5.72, 3.5)], "angles", (5.78, 3.95), lha="left")
    d.arrow([(6.7, 3.25), (7.0, 3.85)])
    d.arrow([(7.92, 3.65), (7.92, 2.8)])
    d.arrow([(7.92, 4.6), (7.92, 4.27)])
    d.arrow([(5.72, 2.7), (5.72, 2.25), (3.52, 2.25), (3.52, 1.95)], "DAC code", (4.6, 2.29))
    d.arrow([(4.45, 1.47), (4.75, 1.47)])
    # FPGA -> ESP32 (UART), ESP32 internal fan-out on a bus left of the boxes
    d.arrow([(8.85, 2.3), (9.27, 2.3), (9.27, 5.0), (9.7, 5.0)])
    d.text(9.06, 2.4, "UART", fs=6.6, ha="center")
    d.ax.plot([9.58, 9.58], [4.75, 1.47], color=LINE, lw=1.0, zorder=1.5)
    d.ax.plot([9.7, 9.58], [4.75, 4.75], color=LINE, lw=1.0, zorder=1.5)
    for y in (3.82, 2.7, 1.47):
        d.arrow([(9.58, y), (9.7, y)])
    # ESP32 -> host / wheels
    d.arrow([(11.75, 3.82), (12.25, 3.82)], "Wi-Fi", (12.07, 3.87), fs=6.8)
    d.arrow([(11.75, 2.7), (12.25, 2.7)], "Wi-Fi", (12.07, 2.75), fs=6.8)
    d.arrow([(11.75, 1.47), (12.25, 1.47)], "PWM", (12.07, 1.52), fs=6.8)
    d.legend(2.5, 0.35)
    d.text(13.25, 0.35, "FPGA: timing-critical acquisition, filtering, FSMs, control law, DAC, framing.  ESP32: network, UI, motor PWM.",
           fs=7.0, ha="right", style="italic")
    d.save("architecture.png")


def pipeline():
    d = D(13.3, 3.9)
    d.frame(0.15, 2.0, 13.0, 1.75, "Analog path (XADC → DAC)", BLUE)
    d.frame(0.15, 0.15, 13.0, 1.7, "Digital-sensor, control and telemetry path", BLUE)
    a = [("XADC sequencer", "VAUX3 + VAUX10\n18.6 k conv/s/ch"), ("1 kHz clock enable", "sample_valid\n(1-clock pulse)"),
         ("Moving average", "16 taps, running sum\nUQ12.0, no overflow"), ("SUN / ECLIPSE", "hysteresis 500 / 250\n100 ms dwell"),
         ("DAC source", "roll / light / wheel /\ntriangle, sat. 0…4095"), ("PWM DAC", "6.1 kHz, 1 kHz updates\n+ DA2 SPI 6.25 MHz")]
    b = [("I²C reader", "500 Hz burst read\n390 kHz fast mode"), ("CORDIC + filter", "complementary\nQ16.16 → Q9.7"),
         ("Fault monitor", "accel/gyro/mag +\nDAC loop-back"), ("PD control", "Kp·e − Kd·ω\nsat. ±4095"),
         ("Framer + CRC-8", "66 B, 100 Hz\nevery 5th IMU sample"), ("UART 460800", "1.43 ms per frame\n→ ESP32")]
    for row, y in ((a, 2.3), (b, 0.43)):
        for i, (t, s) in enumerate(row):
            x = 0.35 + i * 2.15
            d.box(x, y, 1.8, 1.0, t, s, "ours", fs=8.5)
            if i:
                d.arrow([(x - 0.35, y + 0.5), (x, y + 0.5)])
    d.save("fpga_pipeline.png")


def wiring():
    d = D(13.3, 7.0)
    nx = d.box(0.2, 1.4, 2.9, 5.2, "", "", "white")
    d.text(0.3, 6.4, "Nexys A7-100T", fs=9.5, color=TXT, fontweight="bold")
    pins = ["JA1   C17   UART TX", "JA2   D18   I²C SDA", "JA3   E18   I²C SCL", "JA4   G17   latency strobe",
            "JB1   D14   PWM DAC", "JB2   F16   PWM → LED", "JC1-4       Pmod DA2 (optional)",
            "XA1   A13/A14   VAUX3  (LDR)", "XA2   A15/A16   VAUX10 (loop-back)", "USB-UART    telemetry copy",
            "BTNC/U/R/D/L, SW0-15"]
    ys = {}
    for i, p in enumerate(pins):
        y = 6.0 - i * 0.42
        ys[p.split()[0]] = y
        d.text(0.35, y, p, fs=7.8, family="monospace", color=TXT)
    sb = d.box(4.0, 4.7, 3.3, 1.9, "", "", "white")
    d.text(4.1, 6.4, "Sensor breadboard (vertical)", fs=9.5, color=TXT, fontweight="bold")
    d.box(4.15, 5.5, 1.45, 0.62, "MPU6500", "0x68", "ext", fs=8)
    d.box(5.75, 5.5, 1.4, 0.62, "QMC5883P", "0x2C", "ext", fs=8)
    d.box(4.15, 4.8, 3.0, 0.55, "LDR + 15 k / 10 k divider", "", "ext", fs=8)
    fb = d.box(4.0, 1.4, 3.3, 2.9, "", "", "white")
    d.text(4.1, 4.1, "DAC filter + loop-back", fs=9.5, color=TXT, fontweight="bold")
    d.box(4.15, 3.0, 3.0, 0.8, "RC divider", "R chain → node N → R to GND\nC across the lower R", "ext", fs=8)
    d.box(4.15, 2.15, 3.0, 0.6, "node N → XA2 and → Nano A0", "", "ext", fs=7.8)
    d.box(4.15, 1.55, 3.0, 0.45, "LED + resistor on JB2", "", "ext", fs=7.8)
    nano = d.box(8.3, 3.2, 2.5, 3.4, "", "", "ours")
    d.text(8.4, 6.4, "Nano ESP32", fs=9.5, color=TXT, fontweight="bold")
    for i, p in enumerate(["D0    UART RX", "D2    strobe IRQ", "D3    debug out", "A0    ADC scope", "D9/D8 wheel A",
                           "D4/D5 wheel B", "USB-C power + log"]):
        d.text(8.45, 6.0 - i * 0.38, p, fs=7.8, family="monospace", color=TXT)
    drv = d.box(8.3, 0.6, 2.5, 2.0, "", "", "ext")
    d.text(8.4, 2.4, "L9110S driver", fs=9.5, color=TXT, fontweight="bold")
    for i, p in enumerate(["A-IA/A-IB ← D9/D8", "B-IA/B-IB ← D4/D5", "VCC ← 5 V module", "GND common"]):
        d.text(8.45, 2.0 - i * 0.33, p, fs=7.8, family="monospace", color=TXT)
    d.box(11.5, 4.6, 1.6, 1.4, "Wi-Fi", "MQTT broker\n(laptop), browser", "ext", fs=8.5)
    d.box(11.5, 0.6, 1.6, 2.0, "Wheels", "motor A (pitch)\nmotor B (roll)\n5 V module", "ext", fs=8.5)
    d.arrow([(3.1, ys["JA2"]), (4.15, 5.81)], "SDA/SCL", (3.6, 5.9))
    d.arrow([(3.1, ys["XA1"]), (3.55, ys["XA1"]), (3.55, 5.07), (4.15, 5.07)], "VAUX3", (3.62, 4.7), lha="left")
    d.arrow([(3.1, ys["JB1"]), (3.75, ys["JB1"]), (3.75, 3.4), (4.15, 3.4)], "JB1", (3.8, 3.75), lha="left")
    d.arrow([(4.15, 2.45), (3.1, ys["XA2"])], "VAUX10", (3.55, 2.65))
    d.arrow([(3.1, ys["JB2"]), (3.35, ys["JB2"]), (3.35, 1.77), (4.15, 1.77)])
    d.arrow([(3.1, ys["JA1"]), (3.4, ys["JA1"]), (3.4, 6.82), (8.0, 6.82), (8.0, 6.0), (8.3, 6.0)], "JA1 → D0  (UART 460800)", (5.65, 6.86))
    d.arrow([(3.1, ys["JA4"]), (3.25, ys["JA4"]), (3.25, 4.5), (7.85, 4.5), (7.85, 5.62), (8.3, 5.62)], "JA4 → D2  (latency strobe)", (5.65, 4.54))
    d.arrow([(7.15, 2.45), (7.95, 2.45), (7.95, 4.86), (8.3, 4.86)], "N → A0", (7.55, 2.49))
    d.arrow([(9.55, 3.2), (9.55, 2.6)], "4 PWM", (9.62, 2.86), lha="left")
    d.arrow([(10.8, 1.6), (11.5, 1.6)])
    d.arrow([(10.8, 5.3), (11.5, 5.3)], "Wi-Fi", (11.15, 5.34))
    d.box(0.2, 0.08, 12.9, 0.38, "All logic 3.3 V, all grounds common. Motor power only from the separate 5 V module, never from "
          "the Nexys or the Nano. XADC inputs stay below 1.0 V.", "", "note", fs=8)
    d.save("wiring.png")


if __name__ == "__main__":
    os.makedirs(FIG, exist_ok=True)
    architecture(); pipeline(); wiring()
    print("architecture.png, fpga_pipeline.png, wiring.png")
