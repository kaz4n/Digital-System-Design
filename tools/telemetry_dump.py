#!/usr/bin/env python3
"""Decode the FPGA telemetry stream and print it.

Frame: AA 55 LEN <31 x int16 little-endian> CRC8, 100 Hz, 460800 8N1.
CRC-8: poly 0x07, init 0, over LEN + payload (tools/crc8.py). See docs/telemetry_frame.md.

Usage:
    python3 tools/telemetry_dump.py [/dev/ttyUSB1]    # live from the board
    python3 tools/telemetry_dump.py --selftest        # check the decoder
"""
import os
import struct
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from crc8 import crc8  # noqa: E402

N_WORDS = 31
BAUD = 460800          # FPGA UART (top_cubesat BAUD)
LEN = 2 * N_WORDS
NAMES = ["ax", "ay", "az", "temp", "gx", "gy", "gz", "mx", "my", "mz",
         "light", "roll", "pitch", "yaw", "acc_roll", "acc_pitch", "mag_yaw",
         "target_roll", "target_pitch", "cmd_a", "cmd_b", "status", "frame_count",
         "light_raw", "dac", "dac_meas", "xadc_rate", "dac_rate", "status2", "conv_rate", "inj_count"]
Q97 = {"roll", "pitch", "yaw", "acc_roll", "acc_pitch", "mag_yaw",
       "target_roll", "target_pitch"}  # Q9.7 degrees: divide by 128


def checksum(payload):
    return crc8(bytes([LEN]) + payload)


def make_frame(words):
    payload = struct.pack(f"<{N_WORDS}h", *words)
    return bytes([0xAA, 0x55, LEN]) + payload + bytes([checksum(payload)])


class Decoder:
    """Feed bytes in, get decoded frames out. Counts good and bad frames."""

    def __init__(self):
        self.buf = bytearray()
        self.good = 0
        self.bad = 0

    def feed(self, data):
        self.buf += data
        frames = []
        while True:
            i = self.buf.find(b"\xAA\x55")
            if i < 0:
                del self.buf[:-1]          # keep a possible lone 0xAA
                break
            del self.buf[:i]
            if len(self.buf) < 3:
                break
            if self.buf[2] != LEN:         # false sync, skip it
                del self.buf[:2]
                continue
            if len(self.buf) < 3 + LEN + 1:
                break                      # wait for the rest
            payload = bytes(self.buf[3:3 + LEN])
            if checksum(payload) == self.buf[3 + LEN]:
                self.good += 1
                frames.append(dict(zip(NAMES, struct.unpack(f"<{N_WORDS}h", payload))))
                del self.buf[:3 + LEN + 1]
            else:
                self.bad += 1
                del self.buf[:2]           # resync on the next AA 55
        return frames


def show(f):
    parts = []
    for n in NAMES:
        v = f[n]
        parts.append(f"{n}={v / 128:.2f}" if n in Q97 else f"{n}={v}")
    s = f["status"] & 0xFFFF
    parts.append(f"[mpu={s & 1} mag={(s >> 1) & 1} cal={(s >> 2) & 1} "
                 f"A={(s >> 3) & 1} B={(s >> 4) & 1} Kp={(s >> 8) & 15} Kd={(s >> 12) & 15}]")
    print(" ".join(parts))


def selftest():
    words = list(range(-11, 12)) + [0] * (N_WORDS - 23)
    words[21] = 0x1B  # status
    stream = make_frame(words) * 3
    bad = bytearray(make_frame(words)); bad[10] ^= 1          # corrupt payload
    stream = b"\x00\xAA" + stream[:20] + stream[20:] + bytes(bad) + make_frame(words)
    d = Decoder()
    out = []
    for i in range(0, len(stream), 7):                         # odd chunking
        out += d.feed(stream[i:i + 7])
    assert d.good == 4 and d.bad == 1, (d.good, d.bad)
    assert out[0]["ax"] == -11 and out[0]["frame_count"] == 11
    print("selftest PASS (4 good, 1 bad CRC caught)")


def main():
    if "--selftest" in sys.argv:
        return selftest()
    import serial
    port = next((a for a in sys.argv[1:] if not a.startswith("-")), "/dev/ttyUSB1")
    ser = serial.Serial(port, BAUD, timeout=0.1)
    d = Decoder()
    t0, n0, last_print = time.time(), 0, 0.0
    raw = "--raw" in sys.argv  # print every frame instead of ~2 per second
    while True:
        for f in d.feed(ser.read(256)):
            if raw or time.time() - last_print > 0.5:
                show(f)
                last_print = time.time()
        if time.time() - t0 >= 2:
            print(f"-- {(d.good - n0) / (time.time() - t0):.1f} frames/s, "
                  f"good={d.good} bad={d.bad}")
            t0, n0 = time.time(), d.good


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        pass
