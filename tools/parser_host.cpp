// Host build of the ESP32 frame parser (arduino/cubesat_telemetry/frame_parser.h).
// Reads a byte stream on stdin, prints every accepted frame (as hex words) and
// the parser's counters. Driven by tools/fault_inject.py.
//   g++ -O2 -I arduino/cubesat_telemetry tools/parser_host.cpp -o parser_host
#include <cstdio>
#include "frame_parser.h"

int main() {
  FrameParser p;
  int c;
  while ((c = getchar()) != EOF) {
    if (p.feed((uint8_t)c)) {
      printf("F");
      for (int i = 0; i < FP_N_WORDS; i++) printf(" %04x", (uint16_t)p.words[i]);
      printf("\n");
    }
  }
  printf("S ok=%u crc=%u hdr=%u skipped=%u lost=%u restarts=%u\n", p.frames_ok, p.crc_errors,
         p.header_errors, p.bytes_skipped, p.lost_frames, p.restarts);
  return 0;
}
