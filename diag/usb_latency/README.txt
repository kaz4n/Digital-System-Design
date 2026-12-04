CCEN408 CubeSat USB serial timing test (Nexys A7-100T + Nano ESP32)
Disconnect motor power. Close programs using /dev/ttyACM0 and /dev/ttyUSB1.
From diag/usb_latency on Linux, with Vivado 2025.2 and pyserial installed:
    python3 build.py /path/to/CCEN408_Source.zip
    bash run.sh

The test temporarily programs the FPGA over JTAG. The Nano runs its existing
firmware and its normal per-frame USB logging mode. Keep the existing FPGA
JA1 to Nano D0 and common ground. JA4 to D2 also supplies the separate
parser-latency column. The FPGA bitstream from the submission is restored
when the command finishes, including after a failed capture.

The timing tap records the 25 MHz counter when the sensor reader asserts
sample_valid. At each telemetry latch, it stores the most recent IMU sample
timestamp under the transmitted 16-bit frame number. Recent, healthy,
post-calibration samples only are eligible. On receipt of a full newline-
terminated F record from the Nano, the laptop sends its frame number back
through the Nexys USB-UART. The FPGA measures elapsed ticks through receipt
of the checked return packet. It rejects stale or overwritten frame IDs.

The upper bound covers the Nano's real USB output plus receipt by the host
and the acknowledgement back to the FPGA. A result below 10 ms establishes
the target for that sampled frame. A larger upper bound leaves the one-way
time unresolved. The script probes every tenth received record until 100
probes are collected. It reports sequence gaps, unmatched probes, median and
maximum bounds, and writes CSV and JSON files next to this README.
Do not use parser_us as a substitute for this upper bound.

build.py reproduces timing.bit using the source archive in the submission.
usb_timing.sv and tb_usb_timing.sv are the diagnostic RTL and its simulation.
The USB input pin mapping follows the Digilent Nexys A7-100T master XDC:
https://github.com/Digilent/digilent-xdc/blob/master/Nexys-A7-100T-Master.xdc
