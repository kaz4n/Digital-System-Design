# Telemetry frame (FPGA → ESP32)

UART 115200 baud, 8N1, 50 frames per second, 64 bytes per frame (5.56 ms on the wire, 28 % of the link).

| Byte | Value | Meaning |
|---|---|---|
| 0 | `0xAA` | sync 1 |
| 1 | `0x55` | sync 2 |
| 2 | `60` | LEN: number of payload bytes (30 words × 2) |
| 3 … 62 | payload | 30 × int16, **little-endian** (low byte first) |
| 63 | CHK | `(LEN + sum of payload bytes) mod 256` |

The receiver looks for `AA 55`, checks LEN, adds up the bytes and compares against CHK. A frame with a wrong checksum is dropped.

## Payload words

| # | Name | Unit / scale |
|---|---|---|
| 0 | ax | accel x, 16384 = 1 g |
| 1 | ay | accel y |
| 2 | az | accel z |
| 3 | temp | MPU6050 temperature: °C = temp / 340 + 36.53 |
| 4 | gx | gyro x, 131 = 1 °/s (raw, bias **not** removed) |
| 5 | gy | gyro y |
| 6 | gz | gyro z |
| 7 | mx | magnetometer x, raw counts |
| 8 | my | magnetometer y |
| 9 | mz | magnetometer z |
| 10 | light | LDR on XADC, 0 … 4095 = 0 … 1 V (filtered) |
| 11 | roll | fused, **Q9.7 degrees** (128 = 1°) |
| 12 | pitch | fused, Q9.7 |
| 13 | yaw | fused, Q9.7 |
| 14 | acc_roll | accelerometer-only roll, Q9.7 |
| 15 | acc_pitch | accelerometer-only pitch, Q9.7 |
| 16 | mag_yaw | magnetometer-only heading, Q9.7 |
| 17 | target_roll | controller target, Q9.7 |
| 18 | target_yaw | controller target, Q9.7 |
| 19 | cmd_a | wheel A (yaw) command, −4095 … +4095. **The ESP32 drives the motor from this** |
| 20 | cmd_b | wheel B (roll) command, −4095 … +4095. **The ESP32 drives the motor from this** |
| 21 | status | bit field, see below |
| 22 | frame_count | increments every frame (wraps at 65535) |
| 23 | light_raw | last unfiltered XADC light sample (VAUX3), 0 … 4095 = 0 … 1 V |
| 24 | dac | DAC code being output (PWM DAC and Pmod DA2 channel A), 0 … 4095 |
| 25 | dac_meas | DAC loopback: XADC VAUX10 code of the RC-filter node, 0 … 4095 = 0 … 1 V |
| 26 | xadc_rate | light samples (`sample_valid` pulses) in the last second, FPGA-counted |
| 27 | dac_rate | DAC updates in the last second, FPGA-counted |
| 28 | status2 | bit field, see below |
| 29 | conv_rate | raw XADC conversions of VAUX3 in the last second (sequencer) |

## Status bits (word 21)

| Bit | Meaning |
|---|---|
| 0 | MPU6050 answered on I2C |
| 1 | magnetometer answered on I2C |
| 2 | gyro calibration running (keep the cube still) |
| 3 | wheel A enabled (SW0 and sensors OK and not calibrating) |
| 4 | wheel B enabled (SW1 and sensors OK and not calibrating) |

The ESP32 only drives a wheel while its enable bit is set, and stops both wheels if no good frame arrives for 200 ms.
| 5 | wheel A inverted (SW2) |
| 6 | wheel B inverted (SW3) |
| 11:8 | Kp switch value SW[7:4] (Kp = value × 16 per degree) |
| 15:12 | Kd switch value SW[11:8] (Kd = value × 4 per °/s) |

## Status bits 2 (word 28)

| Bit | Meaning |
|---|---|
| 1:0 | DAC source (BTNR cycles): 0 roll, 1 light, 2 wheel A command, 3 1 Hz triangle |
| 2 | 1 = SUN, 0 = ECLIPSE (light hysteresis FSM; ECLIPSE turns the wheels off) |
| 3 | tilt alarm: max(\|roll\|, \|pitch\|) went above 20°, clears below 15° |
| 7:4 | reserved for fault flags |

To add a value: append it to `words` in [top/cubesat_core.sv](../top/cubesat_core.sv) and raise `N_WORDS`. Then update `N_WORDS`/`LEN` and the `Word` enum in the Arduino sketch.
