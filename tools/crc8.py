#!/usr/bin/env python3
"""CRC-8 used by the telemetry frame (same as the FPGA and the ESP32).

    polynomial 0x07 (x^8 + x^2 + x + 1), init 0x00, no reflection, no final XOR
    = "CRC-8/SMBUS". Check value: crc8(b"123456789") == 0xF4.
    Computed over LEN + payload (not over the AA 55 sync bytes).

Run it to print the reference test vectors used by sim/tb_framer.sv.
"""


def crc8_byte(crc, byte):
    crc ^= byte
    for _ in range(8):
        crc = ((crc << 1) ^ 0x07) & 0xFF if crc & 0x80 else (crc << 1) & 0xFF
    return crc


def crc8(data, crc=0):
    for b in data:
        crc = crc8_byte(crc, b)
    return crc


if __name__ == "__main__":
    assert crc8(b"123456789") == 0xF4, hex(crc8(b"123456789"))
    print("crc8('123456789') = 0xF4  (CRC-8/SMBUS check value) OK")
    # tb_framer vectors: LEN + payload of its two test frames
    import struct
    w1 = [0x1234, 0xBEEF, 0x0102, 0x8000, 0xFFFF]
    w2 = [1, 2, 3, 4, 5]
    for w in (w1, w2):
        p = struct.pack("<5H", *w)
        print(f"words {[hex(x) for x in w]}: CRC over LEN+payload = 0x{crc8(bytes([10]) + p):02X}")
