# Oscilloscope checklist (15 minutes, Friday morning)

Everything else is already measured (FPGA counters, XADC loopback, ESP32 ADC, ILA, simulation). These captures only replace the
`[SCOPE CAPTURE PENDING – see docs/scope_checklist.md]` slots in the report and slides.

**Before you start**
- Board running the normal bitstream (`vivado/build_cubesat/.../top_cubesat.bit`), ESP32 running the bridge sketch.
- Ground clip of every probe on a Pmod **GND pin (pin 5 or 11)**. Probes ×10. Nothing above 3.3 V anywhere.
- DAC source = **triangle** (after reset it is already 3; RGB LED16 white). Press BTNR to step through sources if needed.
- Save each capture as PNG (USB stick or phone photo, straight on) with the exact file name below into `docs/evidence/scope/`.
  Then tell Claude "scope captures are in", and it swaps them into the report and the slides.

| # | What | Probe point(s) | Timebase | V/div | Trigger | Save as | Replaces |
|---|---|---|---|---|---|---|---|
| 1 | DAC output, 1 Hz triangle | CH1: RC node N (JXADC pin 2) | 200 ms/div | 200 mV | CH1 rising, 400 mV, Auto | `scope_dac_triangle.png` | Report Fig. "DAC waveform", slide 4 |
| 2 | Raw PWM (period, duty) | CH1: JB1 | 50 µs/div | 1 V | CH1 rising, 1.6 V, Normal | `scope_pwm_raw.png` | Report §9 DAC update / PWM |
| 3 | DAC follows roll | CH1: node N; press BTNR until LED16 red (roll), tilt the cube ±45° | 500 ms/div | 200 mV | Auto (roll) | `scope_dac_roll.png` | slide 4 (optional) |
| 4 | Pmod DA2 SPI frame (only if a DA2 or test clips on JC) | CH1: JC1 SYNC, CH2: JC4 SCLK (CH3: JC2 DINA if 4 ch) | 500 ns/div | 2 V | CH1 falling, 1.6 V, Normal, single | `scope_da2_spi.png` | Report Fig. DA2 timing (hardware) |
| 5 | I²C transaction | CH1: JA3 SCL, CH2: JA2 SDA | 200 µs/div (then zoom 20 µs/div on the first byte) | 1 V | CH2 falling while CH1 high (or CH2 falling, Normal, single) | `scope_i2c.png`, `scope_i2c_zoom.png` | Report Fig. I²C (hardware) |
| 6 | UART frame start | CH1: JA1 (UART TX), CH2: JA4 (latency strobe) | 200 µs/div, then 5 µs/div | 2 V | CH2 rising, 1.6 V, Normal | `scope_uart_frame.png` | Report Fig. UART on the wire |
| 7 | Latency: strobe vs ESP32 done | CH1: JA4 (strobe), CH2: Nano **D3** (debug pin, see note) | 1 ms/div | 2 V | CH1 rising, Normal | `scope_latency.png` | Report §9 latency, slide 6 |

Measurements to read off the scope screen (write them on the photo or in the file name note):
- #1: Vpp (expect ≈ 0.82 V), period (expect 1.024 s).
- #2: period (expect 163.8 µs = 6.10 kHz) and high time.
- #4: SCLK period (expect 160 ns), SYNC low width (expect 2.56 µs).
- #6: bit time (expect 2.17 µs at 460800 baud), first byte 0xAA; whole 66-byte frame ≈ 1.43 ms.
- #7: delay CH1 rising → CH2 rising (expect ≈ 3 ms, must be < 10 ms).

Note for #7: the bridge firmware raises **D3** the moment a frame has passed its CRC check and drops it ~1 ms later, so the
CH1 → CH2 rising-edge delay is the end-to-end latency, measured independently of the firmware's own `micros()` timestamps.

If no Pmod DA2 is available, skip #4: the ILA capture (`docs/evidence/ila/ila_da2_pwm.png`) and the simulation (`docs/evidence/sim/da2_timing.png`) remain the evidence.
