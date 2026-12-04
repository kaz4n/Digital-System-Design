# Final verification and demonstration notes

| What to demonstrate | Recorded result | Where to check it |
|---|---|---|
| Sample the LDR and read back the DAC | XADC samples and DAC updates both run at 1000/s. The independently sampled triangle spans 676 mV peak to peak. | `docs/evidence/loopback_triangle_summary.txt`, `docs/evidence/esp32_burst_summary.txt` |
| Follow the digital sensor path | The ILA captured a register write, repeated START, 14-byte read, final NACK and STOP. | `docs/evidence/ila/ila_measurements.txt` |
| Cover and uncover the LDR | Five SUN/ECLIPSE transitions in the board run. The noisy simulation input switched the FSM once and a single comparator 130 times. | `docs/evidence/ldr_cover_summary.txt`, `docs/evidence/build/testbench_results.txt` |
| Interrupt the telemetry stream | The ESP32 continued receiving after four injected payload faults and fifteen sync faults. In the separate loss test each receiver recorded its full sequence range. | `docs/evidence/button_injection_summary.txt`, `docs/evidence/loss10k_summary.txt` |
| Watch MQTT publication | All 242 messages reached the broker. The longest ESP32 publish interval was 501 ms. Two broker receipt gaps exceeded one second. | `docs/evidence/mqtt_log_summary.txt` |
| Inject a gyro bias using SW12 | The disagreement flag set after 0.50 s, wheel B stayed disabled while flagged, and the flag cleared 0.51 s after the injection ended. | `docs/evidence/fusion_test_summary.txt` |
| Explain the wheel response | On the final build, wheel A controls pitch and B controls roll. Closed-loop simulation measured roll overshoot of 0.81° with proportional control and 0.27° with rate feedback. The hardware demonstration checks direction and shutdown. | `top/cubesat_core.sv`, `docs/evidence/build/testbench_results.txt` |

The hardware recording uses the physical cube, motor driver and live dashboard. Use the timed notes in the presentation deck for the separate five-minute team presentation.
