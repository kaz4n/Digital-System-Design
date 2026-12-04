#!/usr/bin/env python3
"""Subscribe to the CubeSat MQTT telemetry and log it with broker-side receipt times.

Writes docs/evidence/<tag>.csv (receipt time + the main JSON fields) and prints
publication-period statistics: mean / max interval between messages proves the
"MQTT period <= 1 s" target.

Usage: python3 tools/mqtt_logger.py [--host 127.0.0.1] [--seconds 120] [--tag mqtt_log]
Broker: local Mosquitto (docs/mqtt.md). Topic: ccen408/cubesat/telemetry
"""
import argparse
import csv
import json
import os
import statistics
import time

import paho.mqtt.client as mqtt

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
FIELDS = ["seq", "mqtt_seq", "timestamp_ms", "roll", "pitch", "yaw", "light", "dac_value", "dac_source",
          "dac_meas", "sun", "tilt_alarm", "cmd_a", "cmd_b", "status", "status2", "frames_ok",
          "crc_errors", "header_errors", "lost_frames", "xadc_rate_hz", "dac_rate_hz", "latency_us",
          "fault_acc", "fault_mag", "fault_shake", "fault_imu", "fault_inject", "fault_dac"]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--topic", default="ccen408/cubesat/telemetry")
    ap.add_argument("--seconds", type=float, default=120)
    ap.add_argument("--tag", default="mqtt_log")
    ap.add_argument("--csv", help="re-analyse an existing log instead of recording")
    a = ap.parse_args()
    rows = []
    if a.csv:
        for r in csv.DictReader(open(a.csv)):
            rows.append((float(r["receipt_time"]), {k: (int(float(v)) if v not in ("", None) else 0) if k in ("timestamp_ms", "mqtt_seq") else v for k, v in r.items()}))
        return summarize(rows, a)

    def on_msg(client, userdata, msg):
        t = time.time()
        try:
            d = json.loads(msg.payload)
        except ValueError:
            return
        rows.append((t, d))

    c = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2)
    c.on_message = on_msg
    c.connect(a.host, 1883)
    c.subscribe(a.topic)
    c.loop_start()
    t_end = time.time() + a.seconds
    while time.time() < t_end:
        time.sleep(1)
        print(f"\r{len(rows)} messages", end="", flush=True)
    c.loop_stop()
    print()

    return summarize(rows, a, write_csv=True)


def summarize(rows, a, write_csv=False):
    path = os.path.join(ROOT, "docs", "evidence", f"{a.tag}.csv")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path if write_csv else os.devnull, "w") as f:
        f.write("receipt_time," + ",".join(FIELDS) + "\n")
        for t, d in rows:
            f.write(f"{t:.4f}," + ",".join(str(d.get(k, "")) for k in FIELDS) + "\n")
    if len(rows) < 2:
        print("not enough messages")
        return
    iv = [rows[i + 1][0] - rows[i][0] for i in range(len(rows) - 1)]
    pub = [rows[i + 1][1].get("timestamp_ms", 0) - rows[i][1].get("timestamp_ms", 0) for i in range(len(rows) - 1)]
    seqs = [d.get("mqtt_seq", 0) for _, d in rows]
    missing = (seqs[-1] - seqs[0] + 1) - len(seqs)
    txt = (f"MQTT log '{a.tag}': {len(rows)} messages in {rows[-1][0] - rows[0][0]:.1f} s, "
           f"interval mean {statistics.mean(iv) * 1000:.1f} ms, min {min(iv) * 1000:.1f} ms, "
           f"max {max(iv) * 1000:.1f} ms, stdev {statistics.pstdev(iv) * 1000:.1f} ms, "
           f"missing mqtt_seq {missing}; publish interval (ESP32 clock) mean {statistics.mean(pub):.1f} ms, "
           f"pub max {max(pub):.0f} ms; broker gaps > 1 s: {sum(1 for x in iv if x > 1.0)}; "
           f"publication period <= 1000 ms: {'MET' if max(pub) <= 1000 else 'NOT MET'}")
    print(txt)
    with open(os.path.join(ROOT, "docs", "evidence", f"{a.tag}_summary.txt"), "w") as f:
        f.write(txt + "\n")


if __name__ == "__main__":
    main()
