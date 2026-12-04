#!/usr/bin/env python3
"""Guided board session: refreshes the hardware evidence on the current bitstream and firmware.

Runs three recordings back to back and tells the operator what to do and when:
  1. live_test.py  (LDR cover -> SUN/ECLIPSE, BTND/BTNL injection)  -> ldr_cover*, button_injection_summary.txt
  2. frame_log.py fusion (SW12 gyro-bias injection)                   -> fusion_test*
  3. frame_log.py motor  (tilt pitch and roll, wheels enabled)        -> motor_test*
While it runs it saves a dashboard screenshot and the matching MQTT JSON every 4 s to
docs/evidence/dashboard_seq/, then picks the frames that show each state (dashboard_states.png).
Usage: python3 tools/board_session.py [--dash http://10.231.218.168/]
"""
import argparse
import glob
import json
import os
import subprocess
import sys
import threading
import time

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
EV = os.path.join(ROOT, "docs", "evidence")
SEQ = os.path.join(EV, "dashboard_seq")
TOOLS = os.path.join(ROOT, "tools")


def say(msg):
    print("\n" + "=" * 70 + "\n  " + msg.replace("\n", "\n  ") + "\n" + "=" * 70, flush=True)


def cues(plan):
    """plan: list of (seconds_from_start, text); prints each cue at its time."""
    t0 = time.time()
    for t, text in plan:
        while time.time() - t0 < t:
            time.sleep(0.05)
        print(f"  [{t:5.1f} s]  >>> {text}", flush=True)


def run_with_cues(cmd, plan):
    th = threading.Thread(target=cues, args=(plan,), daemon=True)
    p = subprocess.Popen(cmd, cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    th.start()
    out = p.communicate()[0]
    print("\n".join(l for l in out.splitlines() if l.strip())[-1500:], flush=True)


def snapper(url, stop, part=0):
    os.makedirs(SEQ, exist_ok=True)
    if part == 0:
        for f in glob.glob(os.path.join(SEQ, "*")):
            os.remove(f)
    i = 0
    while not stop.is_set():
        t = time.time()
        js = subprocess.run(["timeout", "3", "docker", "exec", "ccen408-mqtt", "mosquitto_sub",
                             "-t", "ccen408/cubesat/telemetry", "-C", "1"], capture_output=True, text=True).stdout
        png = os.path.join(SEQ, f"dash_p{part}_{i:03d}.png")
        subprocess.run(["timeout", "20", "google-chrome", "--headless=new", "--disable-gpu", "--no-sandbox",
                        "--window-size=1280,1900", "--virtual-time-budget=2500", f"--screenshot={png}", url],
                       capture_output=True)
        if js.strip():
            with open(png[:-4] + ".json", "w") as f:
                f.write(js.strip())
        i += 1
        while time.time() - t < 4 and not stop.is_set():
            time.sleep(0.1)


def pick_states():
    """choose one screenshot per state and make a 2x2 montage"""
    from PIL import Image, ImageDraw
    rows = []
    jss = sorted(glob.glob(os.path.join(SEQ, "*.json")))
    for k, js in enumerate(jss):
        # the screenshot renders ~3 s after its MQTT sample: use the next sample (4 s later) for its state
        nxt = jss[k + 1] if k + 1 < len(jss) and jss[k + 1][:-9] == js[:-9] else None
        try:
            if nxt:
                rows.append((js[:-5] + ".png", json.load(open(nxt))))
        except Exception:
            pass
    want = [("ECLIPSE (LDR covered): wheels off", lambda d: d.get("sun") == 0),
            ("CRC / sync injection counted", lambda d: d.get("crc_errors", 0) > 0 or d.get("header_errors", 0) > 0),
            ("SW12 gyro-bias injection: ACC DISAGREE, wheels off", lambda d: d.get("fault_inject") == 1 or d.get("fault_acc") == 1),
            ("tilted: wheel commands active", lambda d: d.get("fault_acc") == 0 and d.get("fault_inject") == 0 and (abs(d.get("cmd_a", 0)) > 100 or abs(d.get("cmd_b", 0)) > 100))]
    tiles = []
    for label, cond in want:
        hit = next((p for p, d in rows if cond(d) and os.path.exists(p)), None)
        if hit:
            im = Image.open(hit).convert("RGB")
            im = im.resize((640, int(im.height * 640 / im.width)))
            ImageDraw.Draw(im).rectangle([0, 0, 640, 26], fill=(0, 71, 186))
            ImageDraw.Draw(im).text((8, 6), label, fill="white")
            tiles.append(im)
            print(f"  state '{label}': {os.path.basename(hit)}")
        else:
            print(f"  state '{label}': not captured")
    if tiles:
        h = max(t.height for t in tiles)
        cols = 2
        rws = (len(tiles) + 1) // 2
        m = Image.new("RGB", (640 * cols, h * rws), "white")
        for k, t in enumerate(tiles):
            m.paste(t, ((k % cols) * 640, (k // cols) * h))
        m.save(os.path.join(EV, "dashboard_states.png"))
        print("  wrote docs/evidence/dashboard_states.png")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--dash", default="http://10.231.218.168/")
    ap.add_argument("--part", type=int, default=0, help="run only part 1, 2 or 3")
    a = ap.parse_args()
    py = sys.executable

    say("Board session (about 3 minutes). Read each cue when it appears.\n"
        "Before we start: cube FLAT and STILL on the table, motor power UNPLUGGED,\n"
        "SW0 + SW1 up (wheels), SW4 up (Kp 16), SW7..5 and SW12 down. Light on.\n"
        "When ready press ENTER here, then press BTNU on the board (keep the cube still 15 s).")
    input()
    print("  recalibrating... keep the cube flat and still", flush=True)
    time.sleep(15)

    stop = threading.Event()
    snap = threading.Thread(target=snapper, args=(a.dash, stop, a.part), daemon=True)
    snap.start()

    if a.part in (0, 1):
      say("PART 1 of 3: sun sensor and link fault injection (60 s)\nUse a phone FLASHLIGHT as the Sun: 'SUN' = flashlight on the LDR, 'ECLIPSE' = cover it completely")
      run_with_cues([py, "tools/live_test.py", "--seconds", "60"], [
        (2, "SUN: shine the flashlight on the LDR"), (7, "ECLIPSE: flashlight away + cover the LDR fully"),
        (12, "SUN"), (17, "ECLIPSE"),
        (22, "SUN"), (27, "ECLIPSE"), (32, "SUN, keep the light on"),
        (38, "press BTND once (CRC error)"), (46, "press BTNL once (sync error)"),
        (55, "wait...")])

    if a.part in (0, 2):
      say("PART 2 of 3: sensor-fusion fault (25 s)")
      run_with_cues([py, "tools/frame_log.py", "fusion", "--seconds", "25"], [
        (5, "flip SW12 UP (fake gyro drift)"), (13, "flip SW12 DOWN"), (20, "wait...")])

    if a.part in (0, 3):
      say("PART 3 of 3: reaction wheels (40 s). PLUG IN the motor power now.\nStarting in 10 s.")
      time.sleep(10)
      run_with_cues([py, "tools/frame_log.py", "motor", "--seconds", "40"], [
        (2, "TILT FORWARD about 15 deg and hold (wheel A)"), (8, "back to FLAT"),
        (12, "TILT BACKWARD about 15 deg and hold (wheel A other way)"), (18, "FLAT"),
        (22, "TILT LEFT (sideways) about 15 deg and hold (wheel B)"), (28, "FLAT"),
        (31, "TILT RIGHT about 15 deg and hold (wheel B other way)"), (37, "FLAT, keep still")])

    stop.set()
    snap.join(timeout=30)
    say("Done. UNPLUG the motor power. Picking dashboard screenshots...")
    pick_states()


if __name__ == "__main__":
    main()
