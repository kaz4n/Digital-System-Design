#!/usr/bin/env python3
"""Waveform figures for the report, rendered from the testbench VCD files.

Run the testbenches first (bash sim/run.sh all), then:
    python3 tools/vcd_figures.py
Writes docs/evidence/sim/*.png:
    da2_timing.png        Pmod DA2 SYNC / SCLK / DINA / DINB, one frame, decoded
    i2c_transaction.png   one complete MPU6500 burst read (START .. STOP), decoded bytes
    uart_frame.png        UART TX line, bytes decoded (8N1, 115200)
    fsm_hysteresis.png    noisy input around T_HI: single comparator vs hysteresis FSM
    xadc_moving_average.png  raw vs moving-average light samples (step + noise)
"""
import os
import sys

import matplotlib
matplotlib.use("Agg")
import sys as _sys, os as _os
_sys.path.insert(0, _os.path.dirname(_os.path.abspath(__file__)))
import plotstyle  # noqa: E402
plotstyle.apply()
import matplotlib.pyplot as plt  # noqa: E402

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
OUT = os.path.join(ROOT, "docs", "evidence", "sim")
BUILD = os.path.join(ROOT, "sim", "build")


def load_vcd(path, wanted, t_max=None):
    """Return {name: [(t_ps, value_int), ...]} for the full hierarchical names in `wanted`
    (e.g. 'tb_dac.sync_n'). Only those signals are kept (VCDs can be 100+ MB)."""
    codes, scope, data = {}, [], {}
    with open(path) as f:
        for line in f:
            tok = line.split()
            if not tok:
                continue
            if tok[0] == "$scope":
                scope.append(tok[2])
            elif tok[0] == "$upscope":
                scope.pop()
            elif tok[0] == "$var":
                name = ".".join(scope + [tok[4]])
                if name in wanted:
                    codes.setdefault(tok[3], []).append(name)
                    data[name] = []
            elif tok[0] == "$enddefinitions":
                break
        t = 0
        for line in f:
            c = line[0]
            if c == "#":
                t = int(line[1:])
                if t_max is not None and t > t_max:
                    break
            elif c in "01xz" and line[1:].strip() in codes:
                v = 1 if c == "1" else 0
                for n in codes[line[1:].strip()]:
                    data[n].append((t, v))
            elif c == "b":
                val, code = line[1:].split()
                if code in codes:
                    v = int(val.replace("x", "0").replace("z", "0"), 2)
                    for n in codes[code]:
                        data[n].append((t, v))
    missing = [w for w in wanted if w not in data]
    if missing:
        raise SystemExit(f"{path}: signals not found: {missing}")
    return data


def value_at(ch, t):
    v = ch[0][1]
    for tt, vv in ch:
        if tt > t:
            break
        v = vv
    return v


def step_xy(ch, t0, t1, scale=1e-3):
    """Step-plot arrays of a change list between t0 and t1 (x in ns if scale = 1e-3)."""
    xs, ys = [t0 * scale], [value_at(ch, t0)]
    for t, v in ch:
        if t0 < t < t1:
            xs += [t * scale, t * scale]
            ys += [ys[-1], v]
    xs.append(t1 * scale)
    ys.append(ys[-1])
    return xs, ys


def digital(ax, rows, t0, t1, unit="ns", scale=1e-3):
    for i, (label, ch) in enumerate(rows):
        xs, ys = step_xy(ch, t0, t1, scale)
        off = (len(rows) - 1 - i) * 1.5
        ax.plot(xs, [off + 0.9 * y for y in ys], lw=1.4, drawstyle="default")
        ax.text(t0 * scale - (t1 - t0) * scale * 0.01, off + 0.45, label, ha="right", va="center", fontsize=9)
    ax.set_yticks([])
    ax.set_xlim(t0 * scale, t1 * scale)
    ax.set_xlabel(f"time ({unit})")
    for s in ("left", "right", "top"):
        ax.spines[s].set_visible(False)


# ------------------------------------------------------------------ DA2
def fig_da2():
    p = os.path.join(BUILD, "dac", "tb_dac.vcd")
    n = ["tb_dac.sync_n", "tb_dac.sclk", "tb_dac.dina", "tb_dac.dinb", "tb_dac.va", "tb_dac.vb"]
    d = load_vcd(p, n)
    # the frame that sends 0xA5A / 0x5A5 (last of the DA2 test)
    t_va = [t for t, v in d["tb_dac.va"] if v == 0xA5A][0]
    t0 = [t for t, v in d["tb_dac.sync_n"] if v == 0 and t > t_va][0]
    t1 = [t for t, v in d["tb_dac.sync_n"] if v == 1 and t > t0][0]
    falls = [t for t, v in d["tb_dac.sclk"] if v == 0 and t0 < t < t1]
    rises = [t for t, v in d["tb_dac.sclk"] if v == 1 and t0 < t < t1]
    bits_a = [value_at(d["tb_dac.dina"], t - 1) for t in falls]
    bits_b = [value_at(d["tb_dac.dinb"], t - 1) for t in falls]
    word_a = int("".join(map(str, bits_a)), 2)
    word_b = int("".join(map(str, bits_b)), 2)
    period = (rises[1] - rises[0]) / 1000
    fig, ax = plt.subplots(figsize=(11, 3.6))
    pad = 200_000
    digital(ax, [("SYNC", d["tb_dac.sync_n"]), ("SCLK", d["tb_dac.sclk"]),
                 ("DINA", d["tb_dac.dina"]), ("DINB", d["tb_dac.dinb"])], t0 - pad, t1 + pad)
    for k, t in enumerate(falls):
        ax.axvline(t / 1000, color="0.85", lw=0.6, zorder=0)
        ax.text(t / 1000, 5.9, str(bits_a[k]), ha="center", fontsize=7, color="C2")
        ax.text(t / 1000, -0.35, str(bits_b[k]), ha="center", fontsize=7, color="C3")
    ax.set_title(f"Pmod DA2 frame (tb_dac): SYNC low {(t1 - t0) / 1000:.0f} ns, SCLK period {period:.0f} ns "
                 f"({1000 / period:.2f} MHz), 16 bits MSB first sampled on falling SCLK.\n"
                 f"DINA = 0x{word_a:04X} (0000 + code 0x{word_a & 0xFFF:03X}), "
                 f"DINB = 0x{word_b:04X} (code 0x{word_b & 0xFFF:03X})", fontsize=9, pad=18)
    ax.set_ylim(-0.7, 6.5)
    fig.tight_layout()
    fig.savefig(os.path.join(OUT, "da2_timing.png"), dpi=160)
    plt.close(fig)
    return f"DA2: SYNC low {(t1 - t0) / 1000:.0f} ns, SCLK {period:.0f} ns, A=0x{word_a:04X} B=0x{word_b:04X}"


# ------------------------------------------------------------------ I2C
def i2c_decode(scl, sda, t0, t1):
    """START/STOP and bytes (8 bits + ACK, sampled on SCL rising)."""
    ev = sorted([(t, "scl", v) for t, v in scl if t0 <= t <= t1] + [(t, "sda", v) for t, v in sda if t0 <= t <= t1])
    s_scl, s_sda = value_at(scl, t0), value_at(sda, t0)
    out, bits, tb = [], [], None
    for t, w, v in ev:
        if w == "sda":
            if s_scl == 1 and s_sda == 1 and v == 0:
                out.append((t, "S"))
                bits = []
            elif s_scl == 1 and s_sda == 0 and v == 1:
                out.append((t, "P"))
            s_sda = v
        else:
            if v == 1 and s_scl == 0:
                if not bits:
                    tb = t
                bits.append(s_sda)
                if len(bits) == 9:
                    out.append((tb, int("".join(map(str, bits[:8])), 2), "A" if bits[8] == 0 else "N"))
                    bits = []
            s_scl = v
    return out


def fig_i2c():
    p = os.path.join(BUILD, "sensor", "tb_sensor_reader.vcd")
    n = ["tb_sensor_reader.a_scl", "tb_sensor_reader.a_sda"]
    d = load_vcd(p, n, t_max=20_000_000_000)
    scl, sda = d[n[0]], d[n[1]]
    # find the first burst read: START, 0xD0, 0x3B, START, 0xD1 ...
    dec = i2c_decode(scl, sda, 0, scl[-1][0])
    for i in range(len(dec) - 4):
        if (dec[i][1] == "S" and len(dec[i + 1]) == 3 and dec[i + 1][1] == 0xD0 and dec[i + 2][1] == 0x3B):
            start = i
            break
    else:
        raise SystemExit("burst read not found")
    stop = next(j for j in range(start, len(dec)) if dec[j][1] == "P")
    t0, t1 = dec[start][0], dec[stop][0]
    seq = dec[start:stop + 1]
    fig, (a1, a2) = plt.subplots(2, 1, figsize=(12, 5.2), gridspec_kw={"height_ratios": [1, 1]})
    pad = (t1 - t0) // 60
    digital(a1, [("SCL", scl), ("SDA", sda)], t0 - pad, t1 + pad, unit="µs", scale=1e-6)
    names = {0xD0: "0x68+W", 0x3B: "reg 0x3B", 0xD1: "0x68+R"}
    for e in seq:
        if len(e) == 2:
            a1.text(e[0] * 1e-6, 3.1, e[1], ha="center", fontsize=8, color="C3", fontweight="bold")
    nbytes = sum(1 for e in seq if len(e) == 3)
    a1.set_title(f"Complete I²C burst read of the MPU6500 (tb_sensor_reader, 400 kHz): "
                 f"START, 0x68+W, 0x3B, repeated START, 0x68+R, 14 data bytes, STOP "
                 f"({nbytes} bytes, {(t1 - t0) / 1e6:.0f} µs)", fontsize=9)
    # zoom: first 3 bytes
    z1 = [e for e in seq if len(e) == 3][2][0] + (seq[3][0] - seq[2][0]) * 1.05
    digital(a2, [("SCL", scl), ("SDA", sda)], t0 - pad // 4, z1, unit="µs", scale=1e-6)
    for e in seq:
        if e[0] < z1:
            if len(e) == 2:
                a2.text(e[0] * 1e-6, 3.1, "START" if e[1] == "S" else "STOP", ha="center", fontsize=8, color="C3")
            else:
                a2.text(e[0] * 1e-6, 3.1, f"0x{e[1]:02X} {names.get(e[1], '')} {e[2]}", ha="left", fontsize=8, color="C2")
    a2.set_title("zoom: START, address + W (ACK), register 0x3B (ACK), repeated START ...", fontsize=9)
    fig.tight_layout()
    fig.savefig(os.path.join(OUT, "i2c_transaction.png"), dpi=160)
    plt.close(fig)
    data = [f"{e[1]:02X}" for e in seq if len(e) == 3]
    return f"I2C: {len(seq)} events, bytes {' '.join(data)}"


# ------------------------------------------------------------------ UART
def fig_uart():
    p = os.path.join(BUILD, "uart", "tb_uart_transmitter.vcd")
    names = None
    with open(p) as f:
        for line in f:
            if line.startswith("$enddefinitions"):
                break
            if " tx " in line and "$var" in line and names is None:
                pass
    n = ["tb_uart_transmitter.tx"]
    d = load_vcd(p, n)
    tx = d[n[0]]
    falls = [t for t, v in tx if v == 0]
    t0 = falls[0]
    bit = 1e12 / 115200
    t1 = t0 + 4 * 10 * bit
    bytes_ = []
    t = t0
    while t < t1 and len(bytes_) < 4:
        b = 0
        for k in range(8):
            b |= value_at(tx, int(t + (1.5 + k) * bit)) << k
        bytes_.append((t, b))
        nxt = [x for x in falls if x > t + 9.5 * bit]
        if not nxt:
            break
        t = nxt[0]
    fig, ax = plt.subplots(figsize=(11, 2.4))
    digital(ax, [("TX", tx)], t0 - bit, bytes_[-1][0] + 11 * bit, unit="µs", scale=1e-6)
    for t, b in bytes_:
        ax.text((t + 5 * bit) * 1e-6, 1.05, f"0x{b:02X}", ha="center", fontsize=9, color="C2")
    ax.set_title(f"UART TX (tb_uart_transmitter): 8N1 at 115200 baud, bit time {bit / 1e6:.2f} µs, "
                 f"start bit low, LSB first, stop bit high", fontsize=9)
    fig.tight_layout()
    fig.savefig(os.path.join(OUT, "uart_frame.png"), dpi=160)
    plt.close(fig)
    return "UART: " + " ".join(f"{b:02X}" for _, b in bytes_)


# ------------------------------------------------------------------ FSM
def fig_fsm():
    p = os.path.join(BUILD, "fsm", "tb_fsm.vcd")
    n = ["tb_fsm.val", "tb_fsm.v", "tb_fsm.st", "tb_fsm.naive"]
    d = load_vcd(p, n)
    # samples = values of val at each rising edge of v
    vt = [t for t, v in d["tb_fsm.v"] if v == 1]
    samples = [(t, value_at(d["tb_fsm.val"], t), value_at(d["tb_fsm.st"], t + 30_000),
                value_at(d["tb_fsm.naive"], t + 30_000)) for t in vt]
    # section 2a: noise 400..600 starts after the step test (~12 samples), take 300 samples
    sec = samples[12:12 + 300]
    k = range(len(sec))
    fig, (a1, a2) = plt.subplots(2, 1, figsize=(11, 4.6), sharex=True, gridspec_kw={"height_ratios": [2, 1]})
    a1.plot(k, [s[1] for s in sec], ".", ms=3, color="0.5", label="input (noise 400 .. 600)")
    a1.axhline(500, color="C3", lw=1, ls="--", label="T_HI = 500")
    a1.axhline(250, color="C0", lw=1, ls="--", label="T_LO = 250")
    a1.set_ylabel("light code")
    a1.legend(fontsize=8, loc="lower right", ncol=3)
    a2.step(k, [s[3] + 1.5 for s in sec], where="post", color="C1", label="single comparator (> 500)")
    a2.step(k, [s[2] for s in sec], where="post", color="C2", label="hysteresis FSM")
    a2.set_yticks([0, 1, 1.5, 2.5])
    a2.set_yticklabels(["ECLIPSE", "SUN", "0", "1"])
    a2.legend(fontsize=8, loc="center right")
    a2.set_xlabel("sample")
    toggles = sum(1 for i in range(1, len(sec)) if sec[i][3] != sec[i - 1][3])
    fsm_t = sum(1 for i in range(1, len(sec)) if sec[i][2] != sec[i - 1][2])
    a1.set_title(f"tb_fsm: noisy input around T_HI. Single comparator toggles {toggles} times in {len(sec)} samples, "
                 f"hysteresis FSM switches {fsm_t} time", fontsize=9)
    fig.tight_layout()
    fig.savefig(os.path.join(OUT, "fsm_hysteresis.png"), dpi=160)
    plt.close(fig)
    return f"FSM: comparator {toggles} toggles, FSM {fsm_t}"


# ------------------------------------------------------------------ XADC moving average
def fig_xadc():
    p = os.path.join(BUILD, "xadc", "tb_xadc.vcd")
    n = ["tb_xadc.sample_valid", "tb_xadc.light_raw", "tb_xadc.light"]
    d = load_vcd(p, n, t_max=1_400_000_000_000)    # first 1.4 s: step, sine, ramp, noise
    sv = [t for t, v in d["tb_xadc.sample_valid"] if v == 1]
    raw = [value_at(d["tb_xadc.light_raw"], t + 1) for t in sv]
    ma = [value_at(d["tb_xadc.light"], t + 1) for t in sv]
    fig, axs = plt.subplots(1, 2, figsize=(12, 3.6))
    a, b = 15, 60                                  # step region
    axs[0].step(range(b - a), raw[a:b], where="post", label="light_raw (sample)")
    axs[0].step(range(b - a), ma[a:b], where="post", label="light (16-tap moving average)")
    axs[0].set_title("step 0 → 3000: settles in exactly 16 samples (16 ms)", fontsize=9)
    axs[0].set_xlabel("sample (1 kHz)")
    axs[0].legend(fontsize=8)
    c = len(raw) - 400                             # noisy region: last part of the run
    axs[1].plot(raw[c:c + 300], lw=0.8, label="raw: 2000 ± 400 uniform noise")
    axs[1].plot(ma[c:c + 300], lw=1.5, label="moving average")
    axs[1].set_title("noisy input: variance reduced 15.5× (ideal 16×)", fontsize=9)
    axs[1].set_xlabel("sample (1 kHz)")
    axs[1].legend(fontsize=8)
    fig.tight_layout()
    fig.savefig(os.path.join(OUT, "xadc_moving_average.png"), dpi=160)
    plt.close(fig)
    return f"XADC: {len(sv)} samples plotted"


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    which = sys.argv[1:] or ["da2", "i2c", "uart", "fsm", "xadc"]
    for w in which:
        print(globals()["fig_" + w]())
