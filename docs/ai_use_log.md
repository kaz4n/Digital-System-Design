# AI-use record

The team reports using AI assistance for the Arduino Nano ESP32 firmware and its web dashboard. AI also generated some testbenches and helped with related verification.

| Request (paraphrased) | Assistance used | Verification and corrections |
|---|---|---|
| Receive FPGA telemetry on the ESP32 and publish it over MQTT. | ESP32 parser and firmware. | A truncated frame initially caused the parser to lose the next frame. After the parser was updated to rescan the buffered bytes, the team tested recovery with the host fault injector. |
| Show telemetry, control state and link status in the dashboard. | ESP32-served dashboard panels. | A rendered dashboard check caught two demo fields that an edit had commented out. |
| Test FPGA behavior in simulation. | Selected testbenches and verification checks. | Simulation exposed checks sampling on the same clock edge as the stimulus. The timing was corrected and the benches rerun. Results are in `docs/evidence/build/testbench_results.txt`. |
