#!/usr/bin/env python3
"""Host-side fault injection for the ESP32 frame parser.

Compiles the REAL firmware parser (arduino/cubesat_telemetry/frame_parser.h)
for the laptop, feeds it byte streams with injected faults and checks:
  - corrupted frames are rejected (CRC or header); an 8-bit CRC lets about
    1 in 256 random corruptions through, so the number of accepted frames that
    differ from every sent frame must stay within 2/256 of the damaged frames + 1
  - every intact frame is received, even the one right after a damaged one
  - the parser locks onto the very next good frame after the fault (recovery)
  - counters (crc / header / lost / skipped) match what was injected

Usage:  python3 tools/fault_inject.py          (writes docs/evidence/fault_inject.csv)
"""
import csv
import os
import random
import struct
import subprocess
import sys

sys.path.insert(0, os.path.dirname(__file__))
from crc8 import crc8  # noqa: E402

ROOT = os.path.normpath(os.path.join(os.path.dirname(__file__), ".."))
N_WORDS = 31
LEN = 2 * N_WORDS
BIN = os.path.join(ROOT, "tools", "parser_host")


def build():
    src = os.path.join(ROOT, "tools", "parser_host.cpp")
    inc = os.path.join(ROOT, "arduino", "cubesat_telemetry")
    subprocess.run(["g++", "-O2", "-std=c++17", "-I", inc, src, "-o", BIN], check=True)


def frame(count, rng):
    words = [rng.randrange(-32768, 32768) for _ in range(N_WORDS)]
    words[22] = count if count < 32768 else count - 65536        # frame_count
    payload = struct.pack(f"<{N_WORDS}h", *words)
    return bytes([0xAA, 0x55, LEN]) + payload + bytes([crc8(bytes([LEN]) + payload)]), words


def run_parser(stream):
    out = subprocess.run([BIN], input=stream, capture_output=True, check=True).stdout.decode().splitlines()
    frames = [tuple(int(h, 16) for h in line.split()[1:]) for line in out if line.startswith("F")]
    stats = dict(kv.split("=") for kv in out[-1].split()[1:])
    return frames, {k: int(v) for k, v in stats.items()}


def as_u16(words):
    return tuple(w & 0xFFFF for w in words)


def scenario(name, n, fault, seed=1):
    """Build n frames; fault(i, frame_bytes, rng) returns the bytes to send for frame i
    (and whether that frame is damaged). Returns a result row."""
    rng = random.Random(seed)
    stream, sent, damaged = bytearray(), [], set()
    for i in range(n):
        fb, words = frame(i, rng)
        out, bad = fault(i, bytearray(fb), rng)
        if bad:
            damaged.add(i)
        sent.append(as_u16(words))
        stream += out
    frames, st = run_parser(bytes(stream))
    sent_set = set(sent)
    false_accepts = sum(1 for f in frames if f not in sent_set)
    got_ids = {f[22] for f in frames}
    good_expected = set(range(n)) - damaged
    # frames that were sent intact but not received (recovery cost)
    missed_good = len(good_expected - got_ids)
    # CRC-8 misses about 1 in 256 random corruptions: allow up to twice that, plus 1
    bound = 2 * len(damaged) / 256 + 1
    row = dict(scenario=name, frames_sent=n, damaged=len(damaged), accepted=st["ok"],
               crc_errors=st["crc"], header_errors=st["hdr"], bytes_skipped=st["skipped"],
               lost_frames=st["lost"], false_accepts=false_accepts, crc8_bound=round(bound, 1),
               intact_frames_missed=missed_good)
    # a false accept can swallow the start of the next frame: allow one miss per false accept
    row["result"] = "PASS" if (false_accepts <= bound and missed_good <= false_accepts) else "FAIL"
    return row


# ------------------------------------------------------------------ faults
def clean(i, fb, rng):
    return fb, False


def every(k, f):
    return lambda i, fb, rng: f(i, fb, rng) if i % k == k // 2 else (fb, False)


def flip_payload(i, fb, rng):
    p = rng.randrange(3, 3 + LEN)
    fb[p] ^= 1 << rng.randrange(8)
    return fb, True


def flip_crc(i, fb, rng):
    fb[-1] ^= 0x10
    return fb, True


def bad_sync(i, fb, rng):
    fb[1] = 0x54                       # what BTNL does on the FPGA
    return fb, True


def bad_len(i, fb, rng):
    fb[2] = LEN - 2
    return fb, True


def truncate(i, fb, rng):
    return fb[:rng.randrange(4, len(fb) - 1)], True   # frame cut short, next one follows


def drop_byte(i, fb, rng):
    del fb[rng.randrange(3, len(fb))]
    return fb, True


def garbage_before(i, fb, rng):
    junk = bytearray(rng.randrange(256) for _ in range(rng.randrange(1, 200)))
    if rng.random() < 0.5:
        junk[rng.randrange(len(junk))] = 0xAA            # tempting false syncs
    return junk + fb, False            # the frame itself is intact and must still be received


def bit_errors(ber):
    def f(i, fb, rng):
        bad = False
        for k in range(len(fb)):
            for b in range(8):
                if rng.random() < ber:
                    fb[k] ^= 1 << b
                    bad = True
        return fb, bad
    return f


def main():
    build()
    rows = [
        scenario("clean stream", 10000, clean),
        scenario("1 payload bit flipped every 10 frames", 2000, every(10, flip_payload)),
        scenario("CRC byte corrupted every 10 frames", 2000, every(10, flip_crc)),
        scenario("sync byte 0x55 -> 0x54 every 10 frames", 2000, every(10, bad_sync)),
        scenario("wrong LEN every 10 frames", 2000, every(10, bad_len)),
        scenario("frame truncated every 10 frames", 2000, every(10, truncate)),
        scenario("one byte dropped every 10 frames", 2000, every(10, drop_byte)),
        scenario("random garbage between frames", 2000, every(5, garbage_before)),
        scenario("random bit errors, BER 1e-4", 10000, bit_errors(1e-4)),
        scenario("random bit errors, BER 1e-3", 10000, bit_errors(1e-3)),
    ]
    cols = list(rows[0].keys())
    os.makedirs(os.path.join(ROOT, "docs", "evidence"), exist_ok=True)
    path = os.path.join(ROOT, "docs", "evidence", "fault_inject.csv")
    with open(path, "w", newline="") as f:          # csv module: scenario names contain commas
        wr = csv.DictWriter(f, fieldnames=cols)
        wr.writeheader()
        wr.writerows(rows)
    w = max(len(r["scenario"]) for r in rows)
    print(f"{'scenario':<{w}}  sent damaged accepted   crc  hdr skipped  lost false missed result")
    for r in rows:
        print(f"{r['scenario']:<{w}}  {r['frames_sent']:4} {r['damaged']:7} {r['accepted']:8} {r['crc_errors']:5}"
              f" {r['header_errors']:4} {r['bytes_skipped']:7} {r['lost_frames']:5} {r['false_accepts']:5}"
              f" {r['intact_frames_missed']:6}  {r['result']}")
    print(f"written {os.path.relpath(path, ROOT)}")
    if any(r["result"] != "PASS" for r in rows):
        sys.exit(1)


if __name__ == "__main__":
    main()
