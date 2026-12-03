#!/usr/bin/env python3
"""Integrated end-to-end run: physical input -> FPGA -> DAC -> ESP32 -> MQTT + dashboard, one timeline.

Three independent recorders run at the same time:
  1. FPGA frames from the Nexys USB-UART (what the FPGA computed and output)
  2. the ESP32 dashboard data path: HTTP GET /data at 10 Hz (exactly what the web page shows)
  3. MQTT messages at the broker (what leaves over Wi-Fi)
Suggested script (DAC source = light, BTNR until RGB LED16 is green):
  cover the LDR -> light falls -> ECLIPSE -> DAC code + loop-back fall -> dashboard + MQTT follow;
  magnet near the magnetometer -> MAG_FAULT; unplug the loop-back wire -> DAC_FAULT.
Writes docs/evidence/integrated_*.csv, integrated_test.png, integrated_test_summary.txt.
Usage: python3 tools/integrated_test.py --esp-ip 192.168.3.155 [--seconds 60]
"""
import argparse
import json
import os
import threading
import time
import urllib.request

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402
import numpy as np  # noqa: E402
import paho.mqtt.client as mqtt  # noqa: E402
import serial  # noqa: E402

from telemetry_dump import BAUD, Decoder  # noqa: E402

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
EV = os.path.join(ROOT, "docs", "evidence")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--seconds", type=float, default=60)
    ap.add_argument("--esp-ip", default="192.168.3.155")
    ap.add_argument("--fpga", default="/dev/ttyUSB1")
    ap.add_argument("--broker", default="127.0.0.1")
    a = ap.parse_args()
    t0 = time.time()
    t_end = t0 + a.seconds
    fpga, web, mq = [], [], []

    def rec_fpga():
        s = serial.Serial(a.fpga, BAUD, timeout=0.1)
        d = Decoder()
        while time.time() < t_end:
            for f in d.feed(s.read(4096)):
                st2 = f["status2"] & 0xFFFF
                fpga.append((time.time() - t0, f["frame_count"] & 0xFFFF, f["light"], f["dac"], f["dac_meas"],
                             (st2 >> 2) & 1, (st2 >> 5) & 1, (st2 >> 9) & 1, st2 & 3))

    def rec_web():
        while time.time() < t_end:
            t1 = time.time()
            try:
                d = json.loads(urllib.request.urlopen(f"http://{a.esp_ip}/data", timeout=1).read())
                web.append((t1 - t0, time.time() - t1, d["seq"], d["light"], d["dac_value"], d["dac_meas"],
                            d["sun"], d["fault_mag"], d.get("fault_dac", 0), d["age"], d["fps"]))
            except Exception:
                web.append((t1 - t0, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1))
            time.sleep(max(0, 0.1 - (time.time() - t1)))

    def on_msg(c, u, m):
        try:
            d = json.loads(m.payload)
            mq.append((time.time() - t0, d["seq"], d["light"], d["dac_value"], d["sun"], d["fault_mag"], d.get("fault_dac", 0)))
        except ValueError:
            pass

    c = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2)
    c.on_message = on_msg
    c.connect(a.broker, 1883)
    c.subscribe("ccen408/cubesat/telemetry")
    c.loop_start()
    th = [threading.Thread(target=rec_fpga), threading.Thread(target=rec_web)]
    for t in th:
        t.start()
    print(f"recording {a.seconds:.0f} s", flush=True)
    for t in th:
        t.join()
    c.loop_stop()

    def save(name, head, rows):
        with open(os.path.join(EV, f"integrated_{name}.csv"), "w") as f:
            f.write(head + "\n")
            for r in rows:
                f.write(",".join(f"{x:.4f}" if isinstance(x, float) else str(x) for x in r) + "\n")
    save("fpga", "t,frame_count,light,dac,dac_meas,sun,mag_fault,dac_fault,dac_source", fpga)
    save("dashboard", "t,http_s,seq,light,dac,dac_meas,sun,mag_fault,dac_fault,age_ms,fps", web)
    save("mqtt", "t,seq,light,dac,sun,mag_fault,dac_fault", mq)

    F, W, M = np.array(fpga, float), np.array([w for w in web if w[1] >= 0], float), np.array(mq, float)

    def edges(arr, col, tcol=0):
        return [(arr[i, tcol], int(arr[i, col])) for i in range(1, len(arr)) if arr[i, col] != arr[i - 1, col]]
    lines = [f"integrated run {a.seconds:.0f} s: {len(F)} FPGA frames, {len(W)} dashboard polls "
             f"(fail {len(web) - len(W)}), {len(M)} MQTT messages"]
    # dashboard freshness: frame counter lag between FPGA and /data
    if len(W):
        lines.append(f"  dashboard /data: response {1000 * np.median(W[:, 1]):.0f} ms median, data age "
                     f"{np.median(W[:, 9]):.0f} ms median / {np.max(W[:, 9]):.0f} ms max, fps {np.median(W[:, 10]):.0f}")
    for name, col_f, col_w, col_m in (("SUN/ECLIPSE", 5, 6, 4), ("MAG_FAULT", 6, 7, 5), ("DAC_FAULT", 7, 8, 6)):
        ef = edges(F, col_f)
        if not ef:
            lines.append(f"  {name}: no change during the run")
            continue
        parts = []
        for t, v in ef:
            tw = next((w[0] for w in W if w[0] >= t and int(w[col_w]) == v), None)
            tm = next((m[0] for m in M if m[0] >= t and int(m[col_m]) == v), None)
            parts.append(f"{v} at {t:.2f} s (dashboard +{(tw - t) * 1000:.0f} ms, MQTT +{(tm - t) * 1000:.0f} ms)"
                         if tw is not None and tm is not None else f"{v} at {t:.2f} s")
        lines.append(f"  {name}: " + "; ".join(parts))
    if len(F):
        lines.append(f"  light range {int(F[:, 2].min())}..{int(F[:, 2].max())}, DAC source {int(F[-1, 8])}, "
                     f"DAC code range {int(F[:, 3].min())}..{int(F[:, 3].max())}")
    txt = "\n".join(lines)
    print(txt)
    open(os.path.join(EV, "integrated_test_summary.txt"), "w").write(txt + "\n")

    fig, (a1, a2, a3) = plt.subplots(3, 1, figsize=(11, 7), sharex=True, gridspec_kw={"height_ratios": [2, 2, 1.3]})
    a1.plot(F[:, 0], F[:, 2], label="FPGA: light (XADC)")
    if len(W):
        a1.plot(W[:, 0], W[:, 3], ".", ms=3, label="dashboard /data: light")
    if len(M):
        a1.plot(M[:, 0], M[:, 2], "x", ms=5, label="MQTT: light")
    a1.set_ylabel("XADC code"); a1.legend(fontsize=8)
    a2.plot(F[:, 0], F[:, 3] * 0.658, label="FPGA: DAC code × 0.658")
    a2.plot(F[:, 0], F[:, 4], label="FPGA: loop-back (VAUX10)")
    if len(W):
        a2.plot(W[:, 0], W[:, 5], ".", ms=3, label="dashboard: loop-back")
    a2.set_ylabel("code"); a2.legend(fontsize=8)
    a3.step(F[:, 0], F[:, 5] + 2.4, where="post", label="SUN")
    a3.step(F[:, 0], F[:, 6] + 1.2, where="post", label="MAG_FAULT")
    a3.step(F[:, 0], F[:, 7], where="post", label="DAC_FAULT")
    a3.set_yticks([]); a3.legend(fontsize=8, loc="right"); a3.set_xlabel("time (s)")
    a1.set_title("Integrated run: physical input → FPGA → DAC → ESP32 dashboard + MQTT (one timeline)", fontsize=10)
    fig.tight_layout()
    fig.savefig(os.path.join(EV, "integrated_test.png"), dpi=150)


if __name__ == "__main__":
    main()
