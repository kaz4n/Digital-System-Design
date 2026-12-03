#!/usr/bin/env python3
"""Figures + measurements from the on-chip logic analyzer (ILA) captures.

Input: docs/evidence/ila/{da2,i2c,uart}.csv  (vivado/ila_capture.tcl)
Output: docs/evidence/ila/*.png and ila_measurements.txt
The ILA samples every 40 ns (25 MHz system clock), 65536 samples = 2.62 ms.
"""
import csv
import os

import matplotlib
matplotlib.use("Agg")
import sys as _sys, os as _os
_sys.path.insert(0, _os.path.dirname(_os.path.abspath(__file__)))
import plotstyle  # noqa: E402
plotstyle.apply()
import matplotlib.pyplot as plt  # noqa: E402

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
DIR = os.path.join(ROOT, "docs", "evidence", "ila")
TS = 40e-9  # sample period


def load(name):
    with open(os.path.join(DIR, name + ".csv")) as f:
        rows = list(csv.reader(f))
    head = rows[0]
    data = [r for r in rows[1:] if r and r[0].strip().lstrip("-").isdigit()]
    cols = {}
    for i, h in enumerate(head):
        key = h.split("/")[-1].split("[")[0]
        cols[key] = [int(r[i], 16) if r[i] not in ("", "X") else 0 for r in data]
    trig = next((k for k, v in enumerate(cols.get("TRIGGER", [])) if v), 0)
    return cols, trig


def find(cols, part):
    for k in cols:
        if part in k:
            return cols[k]
    raise KeyError(part + " in " + ",".join(cols))


def edges(sig, rising=True):
    return [i for i in range(1, len(sig)) if sig[i] != sig[i - 1] and sig[i] == (1 if rising else 0)]


def trace(ax, rows, a, b):
    for k, (label, s) in enumerate(rows):
        off = (len(rows) - 1 - k) * 1.5
        x = [i * TS * 1e6 for i in range(a, b)]
        ax.step(x, [off + 0.9 * v for v in s[a:b]], where="post", lw=1.2)
        ax.text(a * TS * 1e6, off + 0.45, label + "  ", ha="right", va="center", fontsize=8)
    ax.set_yticks([])
    ax.set_xlabel("time (µs) from start of capture")
    for sp in ("left", "right", "top"):
        ax.spines[sp].set_visible(False)


def da2():
    c, trig = load("da2")
    sync, sclk, din = find(c, "sync"), find(c, "sclk"), find(c, "dina")
    pwm, sv, upd = find(c, "dac_led"), find(c, "light_valid"), find(c, "update")
    t0 = edges(sync, False)[0]
    t1 = next(i for i in edges(sync, True) if i > t0)
    falls = [i for i in edges(sclk, False) if t0 < i < t1]
    word = int("".join(str(din[i - 1]) for i in falls), 2)
    sclk_per = (falls[1] - falls[0]) * TS * 1e9
    pr = edges(pwm, True)
    pwm_per = [(pr[i + 1] - pr[i]) * TS * 1e6 for i in range(len(pr) - 1)]
    svr = edges(sv, True)
    ur = edges(upd, True)
    sv_iv = [(svr[i + 1] - svr[i]) * TS * 1e6 for i in range(len(svr) - 1)]
    fig, (a1, a2) = plt.subplots(2, 1, figsize=(11, 5.6))
    trace(a1, [("SYNC", sync), ("SCLK", sclk), ("DINA", din)], t0 - 20, t1 + 20)
    a1.set_title(f"ILA on the board: Pmod DA2 frame on JC. SYNC low {(t1 - t0) * TS * 1e9:.0f} ns, "
                 f"{len(falls)} SCLK falls, SCLK period {sclk_per:.0f} ns, DINA word 0x{word:04X} "
                 f"(code {word & 0xFFF})", fontsize=9)
    trace(a2, [("PWM (JB1)", pwm), ("sample_valid", sv), ("DAC update", upd)], 0, len(pwm))
    a2.set_title(f"same capture, 2.62 ms: PWM period {sum(pwm_per) / max(1, len(pwm_per)):.1f} µs "
                 f"({1e3 / (sum(pwm_per) / max(1, len(pwm_per))):.2f} kHz); sample_valid every "
                 f"{', '.join(f'{v:.1f}' for v in sv_iv)} µs; {len(ur)} DAC updates in window", fontsize=9)
    fig.tight_layout()
    fig.savefig(os.path.join(DIR, "ila_da2_pwm.png"), dpi=160)
    plt.close(fig)
    return (f"DA2: SYNC low {(t1 - t0) * TS * 1e9:.0f} ns, {len(falls)} bits, SCLK {sclk_per:.0f} ns, word 0x{word:04X}; "
            f"PWM period {sum(pwm_per) / max(1, len(pwm_per)):.2f} us; sample_valid intervals {sv_iv} us; "
            f"DAC updates in 2.62 ms: {len(ur)}")


def i2c():
    c, trig = load("i2c")
    keys = list(c.keys())
    scl = c[keys[3 + 6]]          # probe6 = T pin of the SCL output buffer = SCL level
    sda = find(c, "sda_IBUF")
    # decode
    out, bits, st = [], [], None
    for i in range(1, len(scl)):
        if scl[i] and scl[i - 1] and sda[i] != sda[i - 1]:
            out.append((i, "START" if sda[i] == 0 else "STOP"))
            bits = []
        if scl[i] and not scl[i - 1]:
            if not bits:
                st = i
            bits.append(sda[i])
            if len(bits) == 9:
                out.append((st, int("".join(map(str, bits[:8])), 2), "ACK" if bits[8] == 0 else "NACK"))
                bits = []
    stop = next((e[0] for e in out if e[1] == "STOP"), len(scl) - 1)
    fig, ax = plt.subplots(figsize=(12, 3.2))
    a = max(0, out[0][0] - 50)
    trace(ax, [("SCL", scl), ("SDA", sda)], a, min(len(scl), stop + 100))
    for e in out:
        if e[0] > stop:
            break
        ax.text(e[0] * TS * 1e6, 3.05, e[1] if len(e) == 2 else f"{e[1]:02X}", fontsize=7,
                color="C3" if len(e) == 2 else "C2", ha="left")
    data = [f"{e[1]:02X}" for e in out if len(e) == 3 and e[0] <= stop]
    ax.set_title(f"ILA on the board: one complete I²C transaction on JA2/JA3 (real MPU6500 / QMC5883P answers): "
                 f"{len(data)} bytes, {(stop - out[0][0]) * TS * 1e6:.0f} µs", fontsize=9)
    fig.tight_layout()
    fig.savefig(os.path.join(DIR, "ila_i2c.png"), dpi=160)
    plt.close(fig)
    return "I2C: " + " ".join(e[1] if len(e) == 2 else f"{e[1]:02X}{'' if e[2] == 'ACK' else 'N'}" for e in out if e[0] <= stop)


def uart():
    c, trig = load("uart")
    tx, strobe = find(c, "uart_tx"), find(c, "strobe")
    bit = 25e6 / 115200
    st = edges(strobe, True)[0]
    b, i = [], st
    while len(b) < 10:
        i = next((k for k in range(i, len(tx)) if tx[k] == 0 and tx[k - 1] == 1), None)
        if i is None or i + 10 * bit >= len(tx):
            break
        v = sum(tx[int(i + (1.5 + k) * bit)] << k for k in range(8))
        b.append((i, v))
        i = int(i + 9.5 * bit)
    fig, ax = plt.subplots(figsize=(12, 2.8))
    trace(ax, [("latency strobe (JA4)", strobe), ("UART TX (JA1)", tx)], max(0, st - 200), int(b[-1][0] + 10 * bit))
    for k, v in b:
        ax.text((k + 5 * bit) * TS * 1e6, 1.05, f"{v:02X}", ha="center", fontsize=8, color="C2")
    ax.set_title(f"ILA on the board: start of a telemetry frame. Strobe → first start bit "
                 f"{(b[0][0] - st) * TS * 1e6:.2f} µs; bytes AA 55 3E (LEN = 62) ...; bit time {bit * TS * 1e6:.2f} µs",
                 fontsize=9)
    fig.tight_layout()
    fig.savefig(os.path.join(DIR, "ila_uart.png"), dpi=160)
    plt.close(fig)
    return "UART: strobe->start %.2f us, bytes %s" % ((b[0][0] - st) * TS * 1e6, " ".join(f"{v:02X}" for _, v in b))


if __name__ == "__main__":
    lines = [da2(), i2c(), uart()]
    for l in lines:
        print(l)
    with open(os.path.join(DIR, "ila_measurements.txt"), "w") as f:
        f.write("\n".join(lines) + "\n")
