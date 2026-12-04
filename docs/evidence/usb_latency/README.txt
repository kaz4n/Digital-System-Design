Physical capture, 4 December 2026, Group 1 bench.
The temporary timing bitstream was built from the submitted FPGA design.
The Nano ran the installed ESP32 firmware. One in ten USB records was probed.
Each CSV timestamp difference is in 25 MHz FPGA ticks (40 ns per tick).
The FPGA stored sample_valid time under the outgoing telemetry frame number.
The host received the entire matching USB line before returning this number.
The upper bound includes both host software and the return UART packet.

All 100 probes matched healthy frames. Zero USB sequence discontinuities.
Measured bounds: minimum 4.06016 ms, median 4.39344 ms, maximum 8.95812 ms.
The 10 ms limit was met for every probed USB record.

After JTAG restored the submitted image, a separate read-only check received
201 consecutive frames on the Nexys USB-UART with zero CRC errors.
Reproduction materials are in diag/usb_latency/.
