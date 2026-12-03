#!/usr/bin/env python3
"""More testbench waveform figures (run bash sim/run.sh all first):
    fault_monitor.png   tb_fault : disagreement input -> ACC_DISAGREE after 40 samples; shake/mag/IMU flags
    dac_monitor.png     tb_dacmon: loop-back vs commanded code -> DAC_FAULT when the wire is "unplugged"
    crc_frames.png      tb_framer: bytes of normal frames vs an injected one, CRC-8 on the wire
    attitude_fusion.png tb_attitude: fused angles vs accelerometer/magnetometer angles
    pd_law.png          tb_motor : RTL wheel command vs the real-number PD law
Usage: python3 tools/vcd_figures2.py
"""
import os

import matplotlib
matplotlib.use("Agg")
import sys as _sys, os as _os
_sys.path.insert(0, _os.path.dirname(_os.path.abspath(__file__)))
import plotstyle  # noqa: E402
plotstyle.apply()
import matplotlib.pyplot as plt  # noqa: E402
import numpy as np  # noqa: E402

from vcd_figures import load_vcd, value_at, BUILD, OUT  # noqa: E402


def s(v, bits):
    return v - (1 << bits) if v & (1 << (bits - 1)) else v


def at_pulses(d, strobe, names, delay):
    ts = [t for t, v in d[strobe] if v == 1]
    return ts, {n: [value_at(d[n], t + delay) for t in ts] for n in names}


def fig_fault():
    p = os.path.join(BUILD, "fault", "tb_fault.vcd")
    n = ["tb_fault.av", "tb_fault.acc_roll", "tb_fault.acc_disagree", "tb_fault.shake", "tb_fault.mag_fault",
         "tb_fault.imu_fault"]
    d = load_vcd(p, n)
    ts, v = at_pulses(d, "tb_fault.av", n[1:], delay=2_000_000)
    k = np.arange(len(ts))
    roll = np.array([s(x, 32) for x in v["tb_fault.acc_roll"]]) / 65536.0
    stop = min(len(k), 420)
    fig, (a1, a2) = plt.subplots(2, 1, figsize=(11, 4.6), sharex=True, gridspec_kw={"height_ratios": [2, 1.3]})
    a1.plot(k[:stop], roll[:stop], color="C1", label="accelerometer roll − fused roll (test input, deg)")
    a1.axhline(10, color="C3", ls="--", lw=1, label="DIS_HI 10°")
    a1.axhline(5, color="C0", ls="--", lw=1, label="DIS_LO 5°")
    a1.set_ylabel("deg"); a1.legend(fontsize=8, loc="upper right")
    for off, nm in ((3.6, "tb_fault.acc_disagree"), (2.4, "tb_fault.shake"), (1.2, "tb_fault.mag_fault"), (0, "tb_fault.imu_fault")):
        a2.step(k[:stop], np.array(v[nm][:stop]) * 0.9 + off, where="post")
    a2.set_yticks([0.45, 1.65, 2.85, 4.05]); a2.set_yticklabels(["IMU", "MAG", "SHAKE", "DISAGREE"], fontsize=8)
    a2.set_xlabel("IMU sample (200 Hz on the board)")
    a1.set_title("tb_fault: 30 samples of 15° disagreement are ignored, 40 in a row raise ACC_DISAGREE; "
                 "7° keeps it (hysteresis); 3° for 40 samples clears it; then shake (|a| = 2 g)", fontsize=9)
    fig.tight_layout(); fig.savefig(os.path.join(OUT, "fault_monitor.png"), dpi=160); plt.close(fig)
    return "fault_monitor.png"


def fig_dacmon():
    p = os.path.join(BUILD, "dacmon", "tb_dacmon.vcd")
    n = ["tb_dacmon.sv", "tb_dacmon.code", "tb_dacmon.meas", "tb_dacmon.fault"]
    d = load_vcd(p, n)
    ts, v = at_pulses(d, "tb_dacmon.sv", n[1:], delay=20_000)
    k = np.arange(len(ts))
    code, meas, fault = (np.array(v[x], float) for x in n[1:])
    a = max(0, len(k) - 700)
    fig, (a1, a2) = plt.subplots(2, 1, figsize=(11, 4.2), sharex=True, gridspec_kw={"height_ratios": [2, 1]})
    a1.plot(k[a:], code[a:] * 0.658, label="expected = 0.658 × commanded code")
    a1.plot(k[a:], meas[a:], label="XADC loop-back (model)")
    a1.set_ylabel("XADC code"); a1.legend(fontsize=8)
    a2.step(k[a:], fault[a:], where="post", color="C3")
    a2.set_yticks([0, 1]); a2.set_yticklabels(["ok", "DAC_FAULT"]); a2.set_xlabel("XADC sample (1 kHz)")
    a1.set_title("tb_dacmon: after a 0→4095 step (no false alarm), wire off → flag after exactly 100 samples; "
                 "wire back → cleared after 100; PWM stuck high → flagged", fontsize=9)
    fig.tight_layout(); fig.savefig(os.path.join(OUT, "dac_monitor.png"), dpi=160); plt.close(fig)
    return "dac_monitor.png"


def fig_crc():
    p = os.path.join(BUILD, "framer", "tb_framer.vcd")
    n = ["tb_framer.valid", "tb_framer.ready", "tb_framer.data", "tb_framer.clk"]
    d = load_vcd(p, n)
    clk_r = [t for t, v in d["tb_framer.clk"] if v == 1]
    vv, rr, dd = d["tb_framer.valid"], d["tb_framer.ready"], d["tb_framer.data"]
    iv = ir = idd = 0
    frames, cur, last_v = [], [], 0
    for t in clk_r:
        while iv + 1 < len(vv) and vv[iv + 1][0] < t: iv += 1
        while ir + 1 < len(rr) and rr[ir + 1][0] < t: ir += 1
        while idd + 1 < len(dd) and dd[idd + 1][0] < t: idd += 1
        valid, ready, data = vv[iv][1], rr[ir][1], dd[idd][1]
        if valid and ready:
            cur.append(data)
        if last_v and not valid and cur:
            frames.append(cur); cur = []
        last_v = valid
    fr = [f for f in frames if len(f) == 14][:5]
    labels = ["1 normal", "2 normal", "3 BTND: payload bit flipped", "4 normal", "5 BTNL: sync byte broken"]
    fig, ax = plt.subplots(figsize=(11, 3.6))
    ax.set_xlim(-3.2, 14); ax.set_ylim(len(fr) - 0.4, -0.9); ax.axis("off")
    for r, f in enumerate(fr):
        for c, b in enumerate(f):
            col = "#e6f4e1" if c < 2 else "#fbeed5" if c == 13 else "#dbe9f6"
            if (r == 2 and c == 3) or (r == 4 and c == 1):
                col = "#f6b3b3"
            ax.add_patch(plt.Rectangle((c - 0.45, r - 0.35), 0.9, 0.7, fc=col, ec="#555"))
            ax.text(c, r, f"{b:02X}", ha="center", va="center", fontsize=9, family="monospace")
        ax.text(-0.7, r, labels[r] if r < len(labels) else "", ha="right", va="center", fontsize=8)
    for c, t in ((0.5, "sync AA 55"), (2, "LEN"), (7.5, "payload: 5 words, little-endian"), (13, "CRC-8")):
        ax.text(c, -0.7, t, ha="center", fontsize=8, color="#333")
    ax.set_title("tb_framer: bytes on the UART. Frame 3 has bit 0 of its first payload byte flipped but keeps the CRC "
                 "of the true data,\nso a receiver computes E2 ≠ 8A and rejects it; frame 5 has its sync byte broken (54).",
                 fontsize=8.5)
    fig.tight_layout(); fig.savefig(os.path.join(OUT, "crc_frames.png"), dpi=160); plt.close(fig)
    return f"crc_frames.png ({len(fr)} frames)"


def fig_attitude():
    p = os.path.join(BUILD, "attitude", "tb_attitude.vcd")
    n = ["tb_attitude.out_valid", "tb_attitude.roll", "tb_attitude.acc_roll", "tb_attitude.yaw", "tb_attitude.mag_yaw"]
    d = load_vcd(p, n)
    ts, v = at_pulses(d, "tb_attitude.out_valid", n[1:], delay=20_000)
    t = np.array(ts) / 1e12
    q = lambda x: np.array([s(y, 32) for y in x]) / 65536.0
    fig, (a1, a2) = plt.subplots(1, 2, figsize=(11, 3.4))
    a1.plot(t, q(v["tb_attitude.acc_roll"]), ".", ms=2, color="0.6", label="accelerometer roll (CORDIC atan2)")
    a1.plot(t, q(v["tb_attitude.roll"]), lw=1.5, label="fused roll")
    a1.set_xlabel("simulated time (s)"); a1.set_ylabel("deg"); a1.legend(fontsize=8)
    a1.set_title("roll: gyro integration + 1/64 accelerometer correction", fontsize=9)
    a2.plot(t, q(v["tb_attitude.mag_yaw"]), ".", ms=2, color="0.6", label="magnetometer heading")
    a2.plot(t, q(v["tb_attitude.yaw"]), lw=1.5, color="C2", label="fused yaw")
    a2.set_xlabel("simulated time (s)"); a2.legend(fontsize=8)
    a2.set_title("yaw: gyro + 1/128 magnetometer correction, wraps at ±180°", fontsize=9)
    fig.suptitle("tb_attitude: complementary filter on synthetic IMU/magnetometer samples (Q16.16)", fontsize=10)
    fig.tight_layout(); fig.savefig(os.path.join(OUT, "attitude_fusion.png"), dpi=160); plt.close(fig)
    return "attitude_fusion.png"


def fig_pd():
    p = os.path.join(BUILD, "motor", "tb_motor.vcd")
    n = ["tb_motor.update", "tb_motor.roll", "tb_motor.target_roll", "tb_motor.rate_x", "tb_motor.cmd_b",
         "tb_motor.kp_sel", "tb_motor.kd_sel", "tb_motor.enable_b", "tb_motor.invert_b"]
    d = load_vcd(p, n)
    ts, v = at_pulses(d, "tb_motor.update", n[1:], delay=50_000)
    q = lambda x: np.array([s(y, 32) for y in x]) / 65536.0
    err = (q(v["tb_motor.target_roll"]) - q(v["tb_motor.roll"]) + 180) % 360 - 180
    rate = np.array([s(y, 17) for y in v["tb_motor.rate_x"]]) / 131.0
    cmd = np.array([s(y, 13) for y in v["tb_motor.cmd_b"]], float)
    kp = np.array(v["tb_motor.kp_sel"]) * 16.0
    kd = np.array(v["tb_motor.kd_sel"]) * 4.0
    en = np.array(v["tb_motor.enable_b"]); inv = np.array(v["tb_motor.invert_b"])
    law = np.clip((kp * err - kd * rate) * np.where(inv == 1, -1, 1), -4095, 4095) * en
    dev = np.max(np.abs(law - cmd))
    fig, ax = plt.subplots(figsize=(6.5, 4.2))
    ax.plot(law, cmd, "o", ms=6, label="tb_motor updates (RTL)")
    ax.plot([-4300, 4300], [-4300, 4300], "k--", lw=0.8, label="ideal: cmd = sat(Kp·e − Kd·ω)")
    ax.axhline(4095, color="C3", lw=0.8); ax.axhline(-4095, color="C3", lw=0.8)
    ax.set_xlabel("PD law in floating point (counts)"); ax.set_ylabel("RTL command cmd_b (counts)")
    ax.set_title(f"tb_motor: fixed-point PD controller vs the real-number law\nmax deviation {dev:.0f} counts, "
                 "saturation at ±4095", fontsize=9)
    ax.legend(fontsize=8)
    fig.tight_layout(); fig.savefig(os.path.join(OUT, "pd_law.png"), dpi=160); plt.close(fig)
    return f"pd_law.png (max deviation {dev:.0f}, {len(cmd)} points)"


if __name__ == "__main__":
    for f in (fig_fault, fig_dacmon, fig_crc, fig_attitude, fig_pd):
        try:
            print(f())
        except Exception as e:
            print(f.__name__, "FAILED:", repr(e))
