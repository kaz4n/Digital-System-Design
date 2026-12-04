# AI-use record

The team reports using AI assistance for the Arduino Nano ESP32 firmware and its web dashboard. AI also generated some testbenches and helped with related verification.

| Request (paraphrased) | Assistance used | Verification and corrections |
|---|---|---|
| Receive FPGA telemetry on the ESP32 and publish it over MQTT. | ESP32 parser and firmware. | A truncated frame initially caused the parser to lose the next frame. After the parser was updated to rescan the buffered bytes, the team tested recovery with the host fault injector. |
| Show telemetry, control state and link status in the dashboard. | ESP32-served dashboard panels. | A rendered dashboard check caught two demo fields that an edit had commented out. |
| Test FPGA behavior in simulation. | Selected testbenches and verification checks. | Simulation exposed checks sampling on the same clock edge as the stimulus. The timing was corrected and the benches rerun. Results are in `docs/evidence/build/testbench_results.txt`. |

## Pitch and motor updates

The implementation log in commit `d102db9` also attributes the FPGA acquisition path, FSMs, DAC, CRC-8, fault monitor and pitch-controller edits to the assistant. The team disputes those FPGA attributions. The pitch update changed the FPGA controller input and the dashboard display. The motor fix changed the ESP32 PWM frequency and duty limits. These are distinct changes in the source history.

## Submission preparation

An AI assistant helped condense the existing technical report, adapt the slide narration and assemble the upload folder. The report and slide figures were checked against the implementation and measured logs, including wheel-axis assignments and independent receiver counts.

During the final review, Codex checked report and slide claims against the RTL and recorded measurements, corrected the simulation runner and optional synthesis script, added a board-rate testbench check of the IMU sample-to-latch interval, and updated the ESP32 motor wiring-test watchdog. A host check reproduced the diagnostic timeout defect and verified its correction. The revised sketch compiled for the Nano ESP32. The original board captures predate this diagnostic fix. For the later USB-output test, Codex prepared the temporary FPGA timing tap and host tool, simulated the tap, ran the physical capture, and restored the submitted bitstream. The installed Nano firmware was used for the capture.

For the illustrated report revision, Codex edited the prose, arranged the team's bench photographs with their measurements, and plotted the 100 recorded USB timing bounds from the existing CSV. Both report editions use the same technical results.
