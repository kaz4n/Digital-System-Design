# Telemetry frame (FPGA → ESP32)

UART 460800 baud, 8N1, 100 frames per second (one frame every 5th IMU sample at 500 Hz), 66 bytes per frame
(1.43 ms on the wire, 14 % of the link).

| Byte | Value | Meaning |
|---|---|---|
| 0 | `0xAA` | sync 1 |
| 1 | `0x55` | sync 2 |
| 2 | `62` | LEN: number of payload bytes (31 words × 2) |
| 3 … 64 | payload | 31 × int16, **little-endian** (low byte first) |
| 65 | CRC | CRC-8 over LEN + payload |

**CRC-8:** polynomial 0x07 (x⁸ + x² + x + 1), initial value 0x00, MSB first, no reflection, no final XOR (the "CRC-8/SMBUS" variant). Check value: CRC-8 of the ASCII bytes `123456789` = **0xF4**. Reference implementation: [tools/crc8.py](../tools/crc8.py); the same function is in `telemetry_framer.sv`, `frame_parser.h` and the testbenches. The two sync bytes are not included.

## Mapping onto the brief's baseline frame

| Brief field (bytes) | Our frame |
|---|---|
| Start delimiter `AA 55` (2) | bytes 0–1, identical |
| Sequence (1) | word 22 `frame_count`, 16 bit (wraps after 21.8 min instead of 5 s) |
| Primary value (2) | word 11 `roll`, Q9.7 degrees (the tilt estimate of Topic B) |
| Auxiliary value (2) | word 10 `light` (XADC, UQ12.0) and word 24 `dac` (DAC command) |
| Status (1) | words 21 `status` and 28 `status2` (validity, FSM states, wheel enables, fault flags) |
| CRC-8 (1) | byte 65, verified by fault injection (BTND / BTNL, `tools/fault_inject.py`) |
| (extension) | LEN byte + 26 more words: raw sensors, sensor-only angles, controller target/commands, rate counters, loopback |

The brief allows extending the payload when transmitter, receiver and report agree: `cubesat_core.sv`, `frame_parser.h`, `telemetry_dump.py` and this table all use 31 words.

## Receiver and recovery behaviour (ESP32 `frame_parser.h`)

1. **Hunt** for `0xAA`; any other byte is counted in `bytes_skipped`.
2. Next byte must be `0x55` (another `0xAA` restarts the frame), then LEN must be 62. Otherwise `header_errors++`.
3. Collect 62 bytes while updating the CRC, then compare with the CRC byte. Mismatch: `crc_errors++`, the frame is dropped (it never reaches the motors, MQTT or the dashboard).
4. **Resynchronisation:** after any failure the parser drops only the first byte of the failed candidate and re-scans the rest. A truncated frame or one with a missing byte therefore does not take the following frame down with it: its `AA 55` is found again.
5. `lost_frames` = gaps in `frame_count` between consecutive good frames. A jump of 1000 or more is counted as an FPGA restart instead.
6. Motors: a good frame refreshes the 200 ms watchdog. With no good frame for 200 ms both wheels stop.

The same `frame_parser.h` is compiled on the laptop by `tools/fault_inject.py` and fed corrupted, truncated and garbage streams; results are in `docs/evidence/fault_inject.csv`.

## Payload words

| # | Name | Unit / scale |
|---|---|---|
| 0 | ax | accel x, 16384 = 1 g |
| 1 | ay | accel y |
| 2 | az | accel z |
| 3 | temp | MPU6500 temperature: °C = temp / 333.87 + 21 |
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
| 18 | target_pitch | controller target (level reference) for wheel A, Q9.7 |
| 19 | cmd_a | wheel A (pitch) command, −4095 … +4095. **The ESP32 drives the motor from this** |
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
| 30 | inj_count | injected faults so far: bits 7:0 CRC (BTND), bits 15:8 sync (BTNL) |

## Status bits (word 21)

| Bit | Meaning |
|---|---|
| 0 | MPU6500 answered on I2C |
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
| 4 | ACC_DISAGREE: accelerometer angle and fused angle differ by > 10° for 40 samples (0.2 s); clears after 40 samples < 5°. Wheels off |
| 5 | MAG_FAULT: magnetometer NACK or \|m\| outside 1000 … 5000 counts. Yaw from the gyro only |
| 6 | SHAKE: \|a\| outside 0.60 … 1.30 g. Roll/pitch from the gyro only (no accelerometer correction) |
| 7 | IMU_FAULT: MPU NACK or no IMU sample for 50 ms. Wheels off |
| 8 | SW12 fault injection active (gyro x bias of +50 °/s inside the FPGA) |
| 9 | DAC_FAULT: XADC loop-back differs from 0.658 × commanded code by > 250 LSB for 100 ms (analog vs digital cross-check, `DAC/dac_monitor.sv`) |

To add a value: append it to `words` in [top/cubesat_core.sv](../top/cubesat_core.sv) and raise `N_WORDS`. Then update `N_WORDS`/`LEN` and the `Word` enum in the Arduino sketch.
