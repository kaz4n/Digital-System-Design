# Final verification and demonstration notes

| What to demonstrate | Recorded result | Where to check it |
|---|---|---|
| Sample the LDR and read back the DAC | XADC samples and DAC updates both run at 1000/s. The independently sampled triangle spans 676 mV peak to peak. | `docs/evidence/loopback_triangle_summary.txt`, `docs/evidence/esp32_burst_summary.txt` |
| Follow the digital sensor path | The ILA captured a register write, repeated START, 14-byte read, final NACK and STOP. | `docs/evidence/ila/ila_measurements.txt` |
| Cover and uncover the LDR | Eight SUN/ECLIPSE transitions versus 86 raw threshold crossings in the board run. On the noisy simulation input the FSM switched once and a single comparator switched 964 times. | `docs/evidence/ldr_cover_summary.txt`, `docs/evidence/build/testbench_results.txt` |
| Interrupt the telemetry stream | The ESP32 continued receiving after four injected payload faults and fifteen sync faults. In the separate loss test each receiver recorded its full sequence range. | `docs/evidence/button_injection_earlier_summary.txt`, `docs/evidence/loss10k_summary.txt` |
| Watch MQTT publication | All 1801 messages reached the broker in 15 minutes. The longest ESP32 publish interval was 563 ms. One broker receipt gap reached 1.632 s. | `docs/evidence/mqtt_log_15min_summary.txt` |
| Inject a gyro bias using SW12 | The disagreement flag set after 0.81 s, wheel B stayed disabled while flagged, and the flag cleared 0.50 s after the injection ended. | `docs/evidence/fusion_test_summary.txt` |
| Explain the wheel response | On the final build, wheel A controls pitch and B controls roll. Closed-loop simulation measured roll overshoot of 0.81° with proportional control and 0.27° with rate feedback. The hardware demonstration checks direction and shutdown. | `top/cubesat_core.sv`, `docs/evidence/build/testbench_results.txt` |

The hardware recording uses the physical cube, motor driver and live dashboard. Use the timed notes in the presentation deck for the separate team presentation.

## Instructor-style assessment

My estimate is **99/100** if both recordings demonstrate the operating system, all three members explain their own work, and the instructor accepts the substitutions recorded in the report. The upload folder still needs the two team recordings. The rubric gives 60 points for the baseline and 40 for two approved advanced features.

| Criterion | Estimate | Evidence and grading judgment |
|---|---:|---|
| XADC acquisition and scaling | 10/10 | All rubric items have evidence. The ILA measured the 1 ms handshake period. The highest raw LDR code in 6,000 logged frames was 3,577 of 4,095. The 250/500 thresholds correspond to 61/122 mV. Extreme brightness can still clip the divider. |
| Digital sensor interface | 10/10 | The actual MPU register transaction includes a repeated START, data, final NACK and STOP. The simulation also exercises a missing sensor. |
| Analog output | 10/10 | Under the recorded approval for PWM/RC, the bench scope captures the analog waveform, a separate ADC measures 0.676 V peak-to-peak, and the FPGA updates at 1 kHz. For DA2, the ILA shows a 16-bit word in 2.56 µs and the simulation verifies clamping and timing. |
| FPGA filtering and control | 10/10 | Step/noise benches and board logs quantify hysteresis. The two-axis controller has both model and board evidence. |
| FPGA–ESP32 telemetry | 9/10 | Each receiver logged over 21,000 frames without a sequence gap. On-board timing ends at CRC acceptance. Simulation measured at most 2.32 µs from completed IMU sample to frame latch. The brief specifies ESP32 serial output. |
| Verification and integration | 10/10 | Module and integration benches, reproducible builds, post-route timing and individual contributions. This estimate assumes the recordings and defense are complete. |
| Live dashboard | 20/20 | The board captures show live sensor data, actuator commands, DAC and link status during four distinct test conditions. |
| Sensor fusion and fault detection | 20/20 | A known gyro bias causes a measured disagreement, inhibits the wheels, and clears after release. The same capture contains the fault and actuator response. |

The remaining uncertainty is the physical serial-output endpoint. The stored USB logs establish which frames reached the laptop. The logger reads blocks before assigning host timestamps, so those timestamps cannot resolve per-frame output latency to 10 ms. If that exact endpoint is required, use a common-clock capture from the FPGA sample to the agreed output event for the same numbered frame.

### Three answers worth rehearsing

- **Tarek:** Why use the measured DAC gain? The bench fit gave 0.6574 counts per command count against 0.825 nominal. The FPGA compares the readback with a calibrated expectation and requires 100 consecutive out-of-tolerance samples before flagging a fault.
- **Abdulaziz:** What does 7.60 ms measure? JA4 marks the outgoing telemetry latch. The ESP32 timestamps CRC acceptance. The test recorded zero gaps at two independent receivers. The 15-minute MQTT log also separates the 563 ms maximum between publishes from one 1.632 s gap at the broker.
- **Yousef:** What did the wheels prove on the bench? At zero derivative gain, the commands had the restoring direction across 3,994 enabled frames per axis. The 0.81° to 0.27° overshoot comparison comes from the controller running against the wheel model.

A video editor can use the existing footage to put the switch action, dashboard transition and wheel enable on screen together. On the scope slide, use the scope for waveform shape and timing and the independent ADC for the voltage. The engineering argument is the agreement across instruments and the controller's response to an actual fault.
