#!/usr/bin/env python3
"""Diagrams for the report and slides (no data, pure drawing):
    docs/final/fig/architecture.png     system block diagram + partitioning
    docs/final/fig/fpga_pipeline.png    FPGA data path (clock enables, handshakes)
    docs/final/fig/motor_placement.png  reaction-wheel placement in the cube (isometric)
Usage: python3 tools/make_figures.py
"""
import os

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402
from matplotlib.patches import FancyBboxPatch, Polygon, Circle  # noqa: E402

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
OUT = os.path.join(ROOT, "docs", "final", "fig")
C_FPGA, C_ESP, C_IO, C_HOST = "#dbe9f6", "#e6f4e1", "#fbeed5", "#eee6f6"


def box(ax, x, y, w, h, text, fc, fs=9, bold=False, ec="#333"):
    ax.add_patch(FancyBboxPatch((x, y), w, h, boxstyle="round,pad=0.02,rounding_size=0.08", fc=fc, ec=ec, lw=1.1))
    ax.text(x + w / 2, y + h / 2, text, ha="center", va="center", fontsize=fs, fontweight="bold" if bold else None,
            wrap=True)


def arrow(ax, x0, y0, x1, y1, text="", fs=7.5, color="#333", off=(0, 0.12), ha="center"):
    ax.annotate("", xy=(x1, y1), xytext=(x0, y0), arrowprops=dict(arrowstyle="-|>", lw=1.1, color=color))
    if text:
        ax.text((x0 + x1) / 2 + off[0], (y0 + y1) / 2 + off[1], text, fontsize=fs, ha=ha, va="bottom", color=color)


def architecture():
    fig, ax = plt.subplots(figsize=(13, 6.2))
    ax.set_xlim(0, 13); ax.set_ylim(0, 6.2); ax.axis("off")
    # layers
    ax.add_patch(FancyBboxPatch((3.0, 0.3), 5.6, 5.6, boxstyle="round,pad=0.02", fc="#f4f8fc", ec="#6a8caf", lw=1.5))
    ax.text(5.8, 5.65, "Nexys A7-100T FPGA: deterministic real-time plane (25 MHz, clock enables)", ha="center",
            fontsize=10, fontweight="bold", color="#2c4d73")
    ax.add_patch(FancyBboxPatch((9.1, 0.3), 2.3, 5.6, boxstyle="round,pad=0.02", fc="#f5fbf3", ec="#5f9a52", lw=1.5))
    ax.text(10.25, 5.65, "Nano ESP32: service plane", ha="center", fontsize=10, fontweight="bold", color="#3d6b33")
    # I/O
    box(ax, 0.2, 4.4, 2.2, 0.8, "MPU6500 IMU\nI²C 0x68", C_IO)
    box(ax, 0.2, 3.3, 2.2, 0.8, "QMC5883P mag\nI²C 0x2C", C_IO)
    box(ax, 0.2, 2.1, 2.2, 0.8, "LDR divider\n0 … 1 V → VAUX3", C_IO)
    box(ax, 0.2, 0.45, 2.2, 1.25, "RC filter + divider\n(PWM DAC output)\n→ VAUX10 loopback\n+ LED on JB2", C_IO)
    # FPGA blocks
    box(ax, 3.3, 4.0, 1.7, 1.2, "i2c_master +\nsensor_reader\n200 Hz, NACK = fault", C_FPGA, 8)
    box(ax, 3.3, 2.0, 1.7, 1.2, "XADC sequencer\nlight_sensor\n1 kHz sample_valid\nmoving average", C_FPGA, 8)
    box(ax, 5.3, 4.0, 1.5, 1.2, "CORDIC +\ncomplementary\nfilter (Q16.16)\nfault_monitor", C_FPGA, 8)
    box(ax, 5.3, 2.0, 1.5, 1.2, "hysteresis FSMs\nSUN/ECLIPSE\ntilt alarm", C_FPGA, 8)
    box(ax, 7.1, 4.0, 1.3, 1.2, "PD controller\ncmd_a, cmd_b\n±4095", C_FPGA, 8)
    box(ax, 7.1, 2.0, 1.3, 1.2, "telemetry\nframer\nCRC-8, 50 Hz", C_FPGA, 8)
    box(ax, 3.3, 0.55, 3.5, 1.0, "DAC: source mux (BTNR) → PWM DAC 6.1 kHz (JB1)\n+ Pmod DA2 SPI driver (JC), 1 kHz updates", C_FPGA, 8)
    box(ax, 7.1, 0.55, 1.3, 1.0, "UART TX\n115200 8N1", C_FPGA, 8)
    # ESP32 blocks
    box(ax, 9.3, 4.2, 1.9, 0.9, "UART task:\nparser, CRC-8,\nresync, counters", C_ESP, 8)
    box(ax, 9.3, 3.0, 1.9, 0.9, "MQTT JSON 2 Hz\n(PubSubClient)", C_ESP, 8)
    box(ax, 9.3, 1.8, 1.9, 0.9, "web dashboard\n/data 20 Hz", C_ESP, 8)
    box(ax, 9.3, 0.6, 1.9, 0.9, "L9110S PWM\n200 ms watchdog", C_ESP, 8)
    # host
    box(ax, 11.7, 3.0, 1.2, 0.9, "Mosquitto\n(laptop)", C_HOST, 8)
    box(ax, 11.7, 1.8, 1.2, 0.9, "browser", C_HOST, 8)
    box(ax, 11.7, 0.6, 1.2, 0.9, "2 reaction\nwheels", C_IO, 8)
    # arrows
    arrow(ax, 2.4, 4.8, 3.3, 4.7, "SDA/SCL")
    arrow(ax, 2.4, 3.7, 3.3, 4.3)
    arrow(ax, 2.4, 2.5, 3.3, 2.6, "VAUX3")
    arrow(ax, 2.4, 1.6, 3.3, 2.15, "VAUX10", off=(-0.15, 0.05))
    arrow(ax, 5.0, 4.6, 5.3, 4.6)
    arrow(ax, 5.0, 2.6, 5.3, 2.6)
    arrow(ax, 6.8, 4.6, 7.1, 4.6)
    arrow(ax, 6.05, 4.0, 6.05, 3.2)
    arrow(ax, 7.75, 4.0, 7.75, 3.2)
    arrow(ax, 6.05, 2.0, 6.05, 1.55)
    arrow(ax, 7.75, 2.0, 7.75, 1.55)
    arrow(ax, 3.3, 0.9, 2.4, 0.9)
    ax.text(2.85, 0.62, "JB1 PWM", fontsize=7.5, ha="center")
    arrow(ax, 8.4, 1.05, 9.3, 4.45)
    ax.text(8.62, 2.75, "JA1 → D0 UART frames\nJA4 → D2 strobe", fontsize=7.5, rotation=75, ha="center", va="center")
    arrow(ax, 10.25, 4.2, 10.25, 3.9)
    arrow(ax, 9.45, 4.2, 9.45, 2.7)
    arrow(ax, 11.05, 4.2, 11.05, 1.5)
    arrow(ax, 11.2, 3.45, 11.7, 3.45, "Wi-Fi", off=(0, 0.05))
    arrow(ax, 11.2, 2.25, 11.7, 2.25, "Wi-Fi", off=(0, 0.05))
    arrow(ax, 11.2, 1.05, 11.7, 1.05)
    ax.text(6.5, 0.05, "FPGA: timing-critical acquisition, filtering, FSMs, control law, DAC, framing.  "
            "ESP32: networking, UI, motor PWM (from FPGA commands).  UART is the only inter-processor link.",
            ha="center", fontsize=8, style="italic")
    fig.tight_layout()
    fig.savefig(os.path.join(OUT, "architecture.png"), dpi=170)
    plt.close(fig)


def pipeline():
    fig, ax = plt.subplots(figsize=(13, 3.6))
    ax.set_xlim(0, 13); ax.set_ylim(0, 3.6); ax.axis("off")
    stages = [
        ("XADC\nsequencer", "conversions\n~18.6 k/s/ch"),
        ("1 kHz clock\nenable", "sample_valid\n(1-clk pulse)"),
        ("moving avg\n16 taps", "UQ12.0,\nno overflow"),
        ("SUN / ECLIPSE\nhysteresis", "500 / 250,\ndwell 100 ms"),
        ("DAC source\nmux + sat", "0 … 4095,\n1 kHz"),
        ("PWM DAC\n6.1 kHz", "+ DA2 SPI\n6.25 MHz"),
    ]
    for i, (a, b) in enumerate(stages):
        x = 0.2 + i * 2.15
        box(ax, x, 1.9, 1.8, 1.1, a, C_FPGA, 9)
        ax.text(x + 0.9, 1.55, b, ha="center", va="top", fontsize=7.5, color="#444")
        if i:
            arrow(ax, x - 0.35, 2.45, x, 2.45)
    stages2 = [("I²C reader\n200 Hz", "NACK → ok = 0"), ("CORDIC +\ncompl. filter", "Q16.16 → Q9.7"),
               ("fault monitor", "4 flags + policy"), ("PD control", "±4095, sat."), ("framer CRC-8", "50 Hz, 66 B"),
               ("UART 115200", "5.73 ms/frame")]
    for i, (a, b) in enumerate(stages2):
        x = 0.2 + i * 2.15
        box(ax, x, 0.25, 1.8, 0.85, a, "#e9eff6", 8.5)
        ax.text(x + 0.9, 0.12, b, ha="center", va="top", fontsize=7, color="#444")
        if i:
            arrow(ax, x - 0.35, 0.68, x, 0.68)
    ax.text(0.2, 3.35, "Analog path (top) and digital-sensor / control / telemetry path (bottom): single 25 MHz clock, "
            "every rate made with a clock enable, valid/ready handshakes between blocks", fontsize=9)
    fig.tight_layout()
    fig.savefig(os.path.join(OUT, "fpga_pipeline.png"), dpi=170)
    plt.close(fig)


# ---------------------------------------------------------------- isometric cube
def iso(p):
    x, y, z = p
    return (x - y) * 0.866, (x + y) * 0.5 + z


def motor_placement():
    fig, ax = plt.subplots(figsize=(8.5, 7.2))
    ax.set_aspect("equal"); ax.axis("off")
    L = 10.0
    V = lambda x, y, z: iso((x, y, z))
    # back faces (light) then edges
    for face, col in [([(0, 0, 0), (L, 0, 0), (L, L, 0), (0, L, 0)], "#f3f3f3"),
                      ([(0, L, 0), (L, L, 0), (L, L, L), (0, L, L)], "#f7f7f7"),
                      ([(0, 0, 0), (0, L, 0), (0, L, L), (0, 0, L)], "#fafafa")]:
        ax.add_patch(Polygon([V(*p) for p in face], closed=True, fc=col, ec="#999", lw=0.8))
    # wheel A: on the -Y wall (y = 0), mid height, axle along Y, disc in the X-Z plane (pitch)
    import numpy as np
    th = np.linspace(0, 2 * np.pi, 80)
    ax_, az_, ay_ = L / 2 - 1.0, L / 2 - 0.4, 2.2
    ax.add_patch(Polygon([V(ax_ - .5, 0, az_ - .5), V(ax_ + .5, 0, az_ - .5), V(ax_ + .5, 0, az_ + .5), V(ax_ - .5, 0, az_ + .5)], fc="#666", ec="k"))
    ax.plot(*zip(V(ax_, 0, az_), V(ax_, ay_ + 0.6, az_)), color="k", lw=2)
    ax.add_patch(Polygon([V(ax_ + 2.4 * np.cos(t), ay_, az_ + 2.4 * np.sin(t)) for t in th], fc="#e8a33d", ec="#7a4e0a", alpha=.9))
    ax.text(*V(L + 1.2, -1.0, -2.2), "Wheel A (pitch)\nmotor on the -Y wall, mid-height,\naxle ∥ Y, disc in the X–Z plane",
            fontsize=8.5, ha="left", color="#7a4e0a")
    # wheel B: on +X wall (x = L), mid height, axle along X, disc in Y-Z plane
    bx, by, bz = L - 2.2, L / 2, L / 2 + 0.6
    ax.add_patch(Polygon([V(L, by - .5, bz - .5), V(L, by + .5, bz - .5), V(L, by + .5, bz + .5), V(L, by - .5, bz + .5)], fc="#666", ec="k"))
    ax.plot(*zip(V(L, by, bz), V(bx - 0.6, by, bz)), color="k", lw=2)
    ax.add_patch(Polygon([V(bx, by + 2.4 * np.cos(t), bz + 2.4 * np.sin(t)) for t in th], fc="#4f8fd1", ec="#1f4d7a", alpha=.85))
    ax.text(*V(L + 0.5, by + 3.8, bz + 2.8), "Wheel B (roll)\nmotor on the +X wall, mid-height,\naxle ∥ X, disc in the Y–Z plane",
            fontsize=8.5, ha="left", color="#1f4d7a")
    # electronics
    def slab(x, y, z, w, d, h, col, label, dx=0.0, dz=0.0):
        pts = [(x, y, z + h), (x + w, y, z + h), (x + w, y + d, z + h), (x, y + d, z + h)]
        ax.add_patch(Polygon([V(*p) for p in pts], fc=col, ec="k", lw=0.8))
        ax.text(*V(x + w / 2 + dx, y + d / 2, z + h + 0.3 + dz), label, fontsize=7.5, ha="center")
    # vertical sensor breadboard standing in the cube (plane y = L - 0.6), sticking out above the top
    bb = [(2.0, L - 0.6, 1.0), (7.0, L - 0.6, 1.0), (7.0, L - 0.6, L + 4.5), (2.0, L - 0.6, L + 4.5)]
    ax.add_patch(Polygon([V(*p) for p in bb], closed=True, fc="#f2f2f2", ec="#777", lw=1, alpha=.95))
    for (x0, z0, col, lab) in ((2.6, L + 2.9, "#3a7d44", "MPU6500"), (2.6, L + 1.4, "#7b4fa0", "QMC5883P")):
        ax.add_patch(Polygon([V(x0, L - 0.65, z0), V(x0 + 1.6, L - 0.65, z0), V(x0 + 1.6, L - 0.65, z0 + 1.2),
                              V(x0, L - 0.65, z0 + 1.2)], fc=col, ec="k", lw=0.8))
        ax.text(*V(x0 + 2.0, L - 0.65, z0 + 0.6), lab, fontsize=7.5, va="center")
    ax.text(*V(7.3, L - 0.6, L + 3.9), "sensor breadboard (vertical)\nsensor -Y = cube up (Z_b)\n"
            "X_b = X_s,  Y_b = Z_s,  Z_b = -Y_s\nmagnetometer 8+ cm above the motors", fontsize=7.5, ha="left")
    slab(L - 3.4, 0.5, 0, 2.6, 1.2, 0.3, "#c33", "L9110S\ndriver")
    slab(0.5, L - 3.5, 0, 1.6, 2.6, 0.3, "#2a6", "Nano ESP32")
    slab(2.6, 5.0, 0, 1.8, 1.4, 0.4, "#bbb", "5 V module\n(motor power)")
    # front edges
    for a, b in [((0, 0, 0), (L, 0, 0)), ((L, 0, 0), (L, L, 0)), ((0, 0, 0), (0, 0, L)), ((L, 0, 0), (L, 0, L)),
                 ((L, L, 0), (L, L, L)), ((0, 0, L), (L, 0, L)), ((L, 0, L), (L, L, L)), ((0, 0, L), (0, L, L)),
                 ((0, L, L), (L, L, L)), ((0, L, 0), (0, L, L))]:
        ax.plot(*zip(V(*a), V(*b)), color="#555", lw=1)
    # axes
    o = (-2.5, -2.5, 0)
    for d, lab, col in [((3, 0, 0), "X (roll)", "C3"), ((0, 3, 0), "Y (pitch)", "C2"), ((0, 0, 3), "Z (yaw)", "C0")]:
        e = tuple(o[i] + d[i] for i in range(3))
        ax.annotate("", xy=V(*e), xytext=V(*o), arrowprops=dict(arrowstyle="-|>", color=col, lw=1.6))
        ax.text(*V(*[e[i] + 0.35 * d[i] for i in range(3)]), lab, color=col, fontsize=9, ha="center")
    ax.set_title("CubeSat layout: wheels inside the frame, sensors on the vertical breadboard (cube body axes)",
                 fontsize=10)
    ax.autoscale_view()
    fig.tight_layout()
    fig.savefig(os.path.join(OUT, "motor_placement.png"), dpi=170)
    plt.close(fig)


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    motor_placement()   # architecture and pipeline are drawn by tools/diagrams.py
    print("figures in", os.path.relpath(OUT, ROOT))
