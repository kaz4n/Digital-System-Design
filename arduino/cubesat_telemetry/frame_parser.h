// ============================================================================
// frame_parser.h: telemetry frame parser (FPGA -> ESP32), plain C++.
// No Arduino calls, so the SAME code is compiled on the laptop by
// tools/fault_inject.py (tools/parser_host.cpp) and fed corrupted streams.
//
// Frame (docs/telemetry_frame.md):
//   0xAA 0x55 LEN payload[LEN] CRC8      CRC-8 poly 0x07, init 0, over LEN+payload
//
// State machine, one byte at a time (never blocks, never waits):
//   HUNT   : wait for 0xAA                      (other bytes: bytes_skipped++)
//   SYNC2  : need 0x55   (0xAA again: stay)     (else header_errors++)
//   LEN    : need FP_LEN                        (else header_errors++)
//   DATA   : collect LEN bytes, update CRC
//   CRC    : compare -> good frame (frames_ok++) or crc_errors++
//
// Recovery (resynchronisation): the bytes of the current candidate frame are
// kept in raw[]. When the candidate fails (bad 0x55, bad LEN or bad CRC) the
// parser drops only its first byte and re-scans the rest from HUNT. So if a
// frame was truncated or lost a byte, the next frame's AA 55 that was already
// swallowed as "data" is found again and that next frame is NOT lost.
// lost_frames counts gaps in the FPGA's frame_count word.
// ============================================================================
#pragma once
#include <stdint.h>
#include <string.h>

#ifndef FP_N_WORDS
#define FP_N_WORDS 31
#endif
#define FP_LEN (FP_N_WORDS * 2)
#define FP_MAX (FP_LEN + 4)          // AA 55 LEN payload CRC
#define FP_COUNT_WORD 22             // index of frame_count in the payload

static inline uint8_t crc8_byte(uint8_t crc, uint8_t b) {
  crc ^= b;
  for (int i = 0; i < 8; i++) crc = (crc & 0x80) ? (uint8_t)((crc << 1) ^ 0x07) : (uint8_t)(crc << 1);
  return crc;
}

struct FrameParser {
  enum State : uint8_t { HUNT, SYNC2, LEN, DATA, CRC };
  enum Result : uint8_t { NONE, GOOD, FAIL };
  State    st = HUNT;
  uint8_t  idx = 0, crc = 0;
  uint8_t  raw[FP_MAX];             // bytes of the current candidate, raw[0] = 0xAA
  uint8_t  nraw = 0;
  int16_t  words[FP_N_WORDS];       // last good frame
  // statistics
  uint32_t frames_ok = 0, crc_errors = 0, header_errors = 0, bytes_skipped = 0, lost_frames = 0, restarts = 0;
  uint16_t last_count = 0;
  bool     have_count = false;

  // one byte through the state machine
  Result step(uint8_t b) {
    if (st != HUNT) raw[nraw++] = b;
    switch (st) {
      case HUNT:
        if (b == 0xAA) { st = SYNC2; raw[0] = b; nraw = 1; } else bytes_skipped++;
        return NONE;
      case SYNC2:
        if (b == 0x55) { st = LEN; return NONE; }
        if (b == 0xAA) { raw[0] = b; nraw = 1; return NONE; }   // AA AA 55: second AA starts the frame
        header_errors++; return FAIL;
      case LEN:
        if (b == FP_LEN) { crc = crc8_byte(0, b); idx = 3; st = DATA; return NONE; }
        header_errors++; return FAIL;
      case DATA:
        crc = crc8_byte(crc, b);
        if (++idx == FP_LEN + 3) st = CRC;
        return NONE;
      case CRC:
        if (b != crc) { crc_errors++; return FAIL; }
        for (int i = 0; i < FP_N_WORDS; i++) words[i] = (int16_t)(raw[3 + 2 * i] | (raw[4 + 2 * i] << 8));
        frames_ok++;
        {
          uint16_t c = (uint16_t)words[FP_COUNT_WORD];
          uint16_t gap = (uint16_t)(c - last_count - 1);                   // wraps correctly at 65535
          if (have_count) { if (gap < 1000) lost_frames += gap; else restarts++; }   // big jump = FPGA was reset
          last_count = c; have_count = true;
        }
        st = HUNT; nraw = 0;
        return GOOD;
    }
    return NONE;
  }

  // feed one received byte; returns true if at least one good frame completed
  // (words[] then holds the newest one)
  bool feed(uint8_t b) {
    uint8_t q[2 * FP_MAX];          // bytes still to process (replays go in front)
    int head = 0, tail = 0;
    bool got = false;
    q[tail++] = b;
    while (head < tail) {
      Result r = step(q[head++]);
      if (r == GOOD) got = true;
      else if (r == FAIL) {
        // drop the candidate's first byte (0xAA), re-scan the rest
        uint8_t rest[2 * FP_MAX];
        int n = 0;
        for (int i = 1; i < nraw; i++) rest[n++] = raw[i];
        while (head < tail) rest[n++] = q[head++];
        memcpy(q, rest, n); head = 0; tail = n;
        st = HUNT; nraw = 0;
      }
    }
    return got;
  }
};
