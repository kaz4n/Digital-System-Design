# Hardware: wiring and bring-up

All logic levels are **3.3 V**: Nexys A7 Pmods, MPU6500/magnetometer breakouts and the Arduino Nano ESP32 connect directly. **Connect all the GNDs together.**

## Pmod JA: communication

Pmod pin numbering (looking at the connector): top row `1 2 3 4 GND 3V3`, bottom row `7 8 9 10 GND 3V3`.

| JA pin | FPGA pin | Signal | Goes to |
|---|---|---|---|
| 1 | C17 | UART TX | Arduino Nano ESP32 **D0** (RX0) |
| 2 | D18 | I2C SDA | MPU6500 SDA **and** magnetometer SDA |
| 3 | E18 | I2C SCL | MPU6500 SCL **and** magnetometer SCL |
| 5 | GND | GND | sensors GND, Arduino GND |
| 6 | 3V3 | 3.3 V | sensors VCC (both breakouts accept 3.3 V) |

- Both sensors share the same two I2C wires (it's a bus: MPU6500 at 0x68, QMC5883P at 0x2C; the design also supports QMC5883L 0x0D and HMC5883L 0x1E). The bus runs at 390 kHz (fast mode).
- The breakout boards already have 4.7–10 kΩ pull-up resistors on SCL/SDA. If yours doesn't, add 4.7 kΩ from each line to 3.3 V.
- **Our board is really an MPU6500** (WHO_AM_I = 0x70, not 0x68). Same address 0x68 and same raw register layout, so the design works unchanged; only the temperature formula differs: °C = temp / 333.87 + 21.
- **Bring-up note:** with all modules on the bus, nothing answered (no ACK at any address, though the pull-ups were there). With the MPU alone on JA2/JA3 it works. Add the magnetometer back on its own and re-check before connecting anything else.
- MPU **AD0 pin → GND** (or leave it open, most boards pull it down) → address 0x68.
- **Our magnetometer is a QMC5883P** (it answers at address **0x2C**, found with `diag/i2c_scan.sv`). That is `MAG_TYPE = 2`, now the default in [top/top_cubesat.sv](../top/top_cubesat.sv).
- **Sensor orientation on our breadboard** (seen from above, row 1 at the top, both with their pins on the right): MPU X → left, Y → down; magnetometer X → up, Y → left; both Z up. The magnetometer is turned 90° relative to the MPU, so `top_cubesat` sets `MAG_ROT90 = 1` and the core turns its X/Y into the MPU's axes before computing the heading. If you remount a sensor, update this.
- **Magnetometer chip:** read the markings on the little chip. "DA 5883" / "QMC5883L" → `MAG_TYPE = 0` (default). "L883" / "HMC5883L" → set `MAG_TYPE = 1` in [top/top_cubesat.sv](../top/top_cubesat.sv).
- Mount the magnetometer with **its X/Y axes pointing the same way as the MPU's X/Y** (the arrows printed on the boards). Keep it a few cm away from the motors: their magnets disturb it.

## Motor driver: L9110S on the Arduino Nano ESP32

The motors are **not** wired to the FPGA. The FPGA computes the wheel commands and sends them in the telemetry; the ESP32 turns them into PWM.

Driver: **L9110S** dual H-bridge module. It has no enable pin: each motor has two inputs, and the ESP32 puts PWM on one of them and holds the other low.

| Nano pin | L9110S pin | Meaning |
|---|---|---|
| D9 | A-IA (A-1A) | wheel A (pitch), forward PWM |
| D8 | A-IB (A-1B) | wheel A (pitch), backward PWM |
| D4 | B-IA (B-1A) | wheel B (roll), forward PWM |
| D5 | B-IB (B-1B) | wheel B (roll), backward PWM |
| GND | GND | common ground |
| – | VCC | **separate 5 V supply +** (our USB-C 5 V module), not the Nano or the Nexys |

Motor A's two wires go to the module's motor A screw terminal, motor B's to motor B.

| IA | IB | Motor |
|---|---|---|
| PWM | 0 | forward, speed = duty |
| 0 | PWM | backward |
| 0 | 0 | coast (off) |

- **Our setup:** a USB-C source feeding a small 5 V module; its + goes to the L9110S VCC only, its − to the L9110S GND and the Nano GND. The Nano itself is powered from its own USB-C (its VIN pin expects more than 5 V, so do not feed the 5 V module into VIN). The firmware uses a 2 kHz PWM (the L9110S switches too slowly for 20 kHz: the motors started once and then stalled), caps the duty at 80 % and lifts every command above a small deadband to at least 60 % so the geared TT motors start every time (26 % and 45 % did not start them in the cube).
- With valid telemetry, serial command `M` runs a manual wiring test that overrides the wheel enable switches: A forward, A back, B forward, B back, 1.5 s each at 80 %.
- The L9110S uses **one VCC for both logic and motors**: in general connect it to the motor supply (2.5–12 V, e.g. 2 AA/1 Li-ion cell for small 3–6 V motors). Never power the motors from the Nexys or the Nano. Battery minus, module GND, Nano GND and Nexys GND all connected together. 3.3 V inputs from the Nano are enough to switch it.
- Each channel handles about **0.8 A** continuous. Small reaction-wheel motors are fine; a stalled big motor can overheat it.
- If a wheel spins the wrong way, either swap its two motor wires or use the invert switch (SW2 for A, SW3 for B).
- The ESP32 stops both wheels if no good telemetry frame arrives for 200 ms, in both normal control and the manual wiring test. Normal control also requires the corresponding wheel enable, SUN, completed calibration and healthy tilt data.
- The wheels command **a return to the level reference**. **Wheel A** controls **pitch** (tilt about the cube's Y axis): axle horizontal, parallel to Y. **Wheel B** controls **roll** (tilt about X): axle horizontal, parallel to X. Yaw is free. The reference is the attitude when the gyro calibration ends, so calibrate (BTNU) with the cube flat.

## JXADC: light sensor (LDR)

The XADC measures **0 – 1 V** (anything above 1 V reads as the maximum, 4095). Use the 0–1 V measurement range when scaling a signal. The divider used:

```
3.3V ──[ 15 kΩ ]──[ LDR ]──┬──[ 10 kΩ ]── GND
                           │
                           └──► JXADC pin 1 (XA1_P, FPGA A13)
                                JXADC pin 7 (XA1_N, FPGA A14) ──► GND
```

Use the JXADC header's own 3V3 and GND pins for the divider (never 5 V).

V = 3.3 × 10k / (25k + R_LDR). The LDR's resistance **drops** as light increases, so more light gives a higher voltage. The highest possible voltage is 1.32 V (LDR shorted): above the 1 V measurement range. The channel saturates if the LDR falls below about 8 kΩ, so code 4095 cannot distinguish brighter inputs:

| Light | R_LDR | Volts | `light` reading |
|---|---|---|---|
| (LDR shorted) | 0 | 1.32 V | 4095 (clipped) |
| bright / torch | 1 kΩ | 1.27 V | 4095 (clipped) |
| room | 10 kΩ | 0.94 V | ~3860 |
| dark | 100 kΩ | 0.26 V | ~1080 |

(Exact values depend on your LDR. For the full range without clipping, make the top resistor at least 23 kΩ, e.g. add a 10 kΩ in series with the 15 kΩ. That is optional: no code change is needed either way.)

## DAC output (PWM DAC on JB, Pmod DA2 on JC) and loopback

The course asks for a Pmod DA2. We have none, so the instructor approved a **PWM DAC**: JB1 outputs a 6.1 kHz PWM whose duty = code / 4096, and an RC filter turns it into a voltage. The Pmod DA2 driver still runs and its SPI lines are on **JC1..JC4** (SYNC, DINA, DINB, SCLK); plug a DA2 into the top row of JC and it outputs the same code on channel A (and 4095 − code on B).

```
JB1 (PWM, 0/3.3 V) ──[10k]──[10k]──[10k]──┬──────────► JXADC pin 2 (XA2_P = VAUX10)
                                          │  └───────► Nano A0 (ESP32 ADC, second "scope")
                                    [10k] ┴ [10 µF +]
                                          │
GND (JB pin 5) ───────────────────────────┴──────────► JXADC pin 8 (XA2_N)

JB2 (same PWM) ──[1k]──►|── GND        LED: brightness follows the DAC value
JA4 (latency strobe) ─────────────────────────────────► Nano D2
```

| Quantity | Value |
|---|---|
| Divider | 10 k / (30 k + 10 k) = 0.25 → full scale 3.3 V × 0.25 = **0.825 V** (< 1.0 V XADC limit) |
| Code at the XADC | dac_meas = V_node / 1.0 V × 4096 = **0.825 × code** (4095 → 3378) |
| Filter | R_th = 30 k ∥ 10 k = 7.5 kΩ, C = 10 µF → τ = 75 ms, f_c = 2.1 Hz |
| Ripple at 6.1 kHz | ≈ 0.825 V × D(1−D) × T / τ ≈ 0.45 mV at 50 % (< 2 LSB) |
| 1 Hz triangle | passes with ~75 ms lag and slightly rounded corners |

- Never connect the PWM pin straight to JXADC: use the attenuating RC network shown above.
- With 4.7 µF instead of 10 µF: τ = 35 ms, f_c = 4.5 Hz, ripple ≈ 1 mV (4 LSB). Fine too.
- **BTNR** cycles the DAC source: 0 roll angle (±90° → 0..4095), 1 light, 2 wheel A command, 3 1 Hz triangle (default after reset). RGB LED16 shows it: red, green, blue, white.

## Arduino Nano ESP32

| Nano pin | Connect to |
|---|---|
| D0 (RX0) | JA pin 1 (UART TX from FPGA) |
| D9, D8, D4, D5 | L9110S motor inputs (see above) |
| D2 | JA4 latency strobe |
| A0 | DAC RC node (optional, ESP32-ADC scope) |
| GND | JA GND |
| USB-C | laptop (power + Serial Monitor) |

- **Serial Monitor silent after an upload?** The sketch is running; the Nano ESP32's USB serial sometimes stays mute after a DFU upload (seen here on every other upload). Upload again, or unplug and replug the USB cable.

## Board controls

| Control | Function |
|---|---|
| CPU RESET (red) | reset everything; gyro calibration starts again |
| **BTNU** | recalibrate gyro: keep the cube still for ~1.3 s (LED3 on while calibrating) |
| **BTNC** | level reference = current pitch and roll |
| **BTNR** | next DAC source (roll, light, wheel A, triangle) |
| SW0 / SW1 | enable wheel A (pitch) / wheel B (roll) |
| SW2 / SW3 | invert wheel A / wheel B direction |
| SW7..SW4 | Kp = value × 16 PWM counts per degree (e.g. 0100 → 64) |
| SW11..SW8 | Kd = value × 4 PWM counts per °/s (e.g. 0010 → 8) |

| LED | Meaning |
|---|---|
| LED0 | heartbeat (design is running) |
| LED1 | MPU6500 OK |
| LED2 | magnetometer OK |
| LED3 | calibrating gyro |
| LED4 / LED5 | wheel A / wheel B is being driven |
| LED6 | SUN (light above the hysteresis threshold); off = ECLIPSE, wheels off |
| LED7 | tilt alarm (\|roll\| or \|pitch\| > 20°) |
| LED15..LED8 | light level bar |
| RGB LED16 | DAC source: red roll, green light, blue wheel A, white triangle |
| RGB LED17 | green SUN, blue ECLIPSE, red tilt alarm |

## Bring-up order (do it one piece at a time)

1. **UART link:** build `step1` (see [step1_uart_link.md](step1_uart_link.md)) and check the counting bytes on the Arduino.
2. **Sensors:** build the full design (`vivado -mode batch -source vivado/build.tcl`). With only the sensors wired, LED1/LED2 should light. Then upload `arduino/cubesat_telemetry` and open the dashboard. Tilt the cube: roll/pitch must follow, and "sensor only" and "fused" should agree when it's still.
3. **Axes check:** tilt the right side (+X face) **down**. Pitch changes, and roll should stay near 0. Tip the +Y side down: roll changes. Turn the cube counter-clockwise seen from above: yaw goes **up**. If the 3D cube on the page turns the wrong way, flip the sign in `SIGN` at the top of the dashboard's script.
4. **Light:** cover the LDR, then shine a torch on it. The bar should move. If it stays at 0, check the wiring to JXADC pin 1/7.
5. **Motors, one wheel at a time,** with the cube hanging from a string or sitting on a turntable:
   - First with the motor battery **unplugged**: turn SW0 on and tilt/turn the cube. PWM must appear on D9 on one side of the target and on D8 on the other side (an LED + 1 kΩ from each pin to GND shows it). Pull the JA1 wire: everything must switch off within 0.2 s. Then plug in the battery.
   - SW7..4 = `0010` (Kp = 32), SW11..8 = `0000` (Kd = 0). Press BTNC to set the target, then turn on SW0.
   - Rotate the cube by hand: the wheel should spin so that the cube is pushed **back**. If it pushes the cube further away, turn SW2 on (invert).
   - Increase Kp until it returns quickly. Then add Kd (start with `0001`) until it stops swinging back and forth.
   - Repeat with wheel B (SW1, SW3).

## Tuning notes

- A DC motor driven with a voltage mostly sets the wheel's **speed**. The cube only feels a torque while the wheel speeds up or slows down. That's why a pure P controller makes it swing: the D term (gyro rate) adds the damping.
- If the wheel saturates (cmd stuck at ±4095), the wheel has reached top speed and can't push any more. Lower Kp, or start closer to the target.
- The magnetometer yaw assumes the cube is roughly level. Strong tilts or nearby motors/steel make yaw jump. Without a magnetometer, yaw drifts slowly (gyro only).
