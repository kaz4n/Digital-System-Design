# FPGA CubeSat Attitude Demo

A small CubeSat demo on a **Nexys A7** FPGA:
- reads an **MPU6050** IMU and a **magnetometer** over I²C
- reads a **light sensor (LDR)** with the FPGA's built-in ADC (XADC)
- estimates **roll / pitch / yaw** with a fixed-point complementary filter
- computes **two reaction-wheel commands** with a PD controller, to hold an orientation
- streams everything over UART to an **Arduino Nano ESP32**, which drives the **motor driver** from those commands and serves a live **web dashboard** over Wi-Fi

```
 MPU6050 ─┐ I2C                                               UART 115200             Wi-Fi
 QMC5883 ─┴──► ┌──────── Nexys A7 (Artix-7) ────────┐  telemetry + wheel cmds  ┌────────────┐ ─────► browser
 LDR ─────────►│ sensors → CORDIC + compl. filter   │ ────────────────────────►│ Nano ESP32 │       (3D cube, charts)
               │        → PD controller (cmd_a/b)   │                          │ web server │
               └────────────────────────────────────┘                          │ PWM ───────┼──► motor driver ──► 2 reaction wheels
                                                                               └────────────┘
```
Only the sensors are wired to the FPGA. The FPGA does all the maths, including the controller, and the ESP32 just turns the commands into PWM.

## Folders

| Folder | Contents |
|---|---|
| `fixed point/` | fixed-point converter, multiplier, add/sub, shift (used by the filter and controller) |
| `UART Controller/` | baud generator, UART transmitter, `uart_transmitter` wrapper |
| `I2C/` | `i2c_master` (byte level), `sensor_reader` (MPU6050 + magnetometer) |
| `XADC/` | `xadc_reader` (XADC sequencer: VAUX3 LDR + VAUX10 DAC loopback), `light_sensor` (1 kHz `sample_valid`, moving average) |
| `Filter/` | `moving_average` (16-sample running sum) |
| `Control/` | `hysteresis_fsm` (sun/eclipse, tilt alarm), `debounce`, `rate_counter` |
| `DAC/` | `pwm_dac` (JB1), `da2_driver` (Pmod DA2 SPI on JC), `dac_source` (source mux + 1 Hz triangle) |
| `Attitude/` | `cordic_atan2`, `attitude_filter` (complementary filter) |
| `Motor/` | `attitude_controller` (PD controller; its commands go to the ESP32 in the telemetry) |
| `Telemetry/` | `telemetry_framer` (frame format in [docs/telemetry_frame.md](docs/telemetry_frame.md)) |
| `top/` | `top_cubesat` + `cubesat_core` (full design), `top_step1` (UART link test) |
| `constraints/` | Nexys A7 pin files |
| `sim/` | testbenches, I2C device model, `run.sh`, `synth_check.sh` |
| `vivado/` | `build.tcl`: command-line bitstream build |
| `arduino/` | `cubesat_telemetry` (bridge + dashboard), `step1_uart_rx` (link test) |
| `docs/` | [how it works](docs/how_it_works.md), [hardware & wiring](docs/hardware.md), [step 1](docs/step1_uart_link.md), [frame format](docs/telemetry_frame.md), [Linux hand-off prompt](docs/linux_handoff_prompt.md) |

## Quick start

**1. Simulate (Ubuntu or WSL, needs Verilator ≥ 5, e.g. the oss-cad-suite release in ~/tools):**
```bash
bash sim/run.sh all        # 11 testbenches, each prints PASS/FAIL
bash sim/run.sh top        # just the whole-system test (~1 min)
bash sim/synth_check.sh    # optional: Yosys synthesis + resource count
```

**2. Build the bitstream (Vivado):**
```bash
vivado -mode batch -source vivado/build.tcl                     # Nexys A7-100T
vivado -mode batch -source vivado/build.tcl -tclargs cubesat xc7a50ticsg324-1L   # -50T
```
Then program the board with `vivado/build_cubesat/cubesat.runs/impl_1/top_cubesat.bit`.

**3. Wire it up:** see [docs/hardware.md](docs/hardware.md). In short:
- JA1 → ESP32 D0
- JA2/JA3 → I²C SDA/SCL
- Nano ESP32 D9/D8 (wheel A) and D4/D5 (wheel B) → L9110S motor driver
- JXADC1 → LDR divider (15 kΩ + LDR + 10 kΩ from the JXADC 3V3; never 5 V)

**4. ESP32:**
- Open `arduino/cubesat_telemetry/cubesat_telemetry.ino` in the Arduino IDE, board "Arduino Nano ESP32", and upload. It also drives the motors (stops them if the FPGA goes silent for 200 ms).
- Libraries: `arduino-cli lib install PubSubClient`. Copy `secrets.example.h` to `secrets.h` (git-ignored) with your Wi-Fi and the broker IP.
- MQTT broker on the laptop: see [docs/mqtt.md](docs/mqtt.md). Topic `ccen408/cubesat/telemetry`.
- Dashboard: the ESP32's IP (Serial Monitor), or join **CubeSat-FPGA** (password `cubesat123`) and open **http://192.168.4.1**.

**Dashboard without hardware:** open `arduino/cubesat_telemetry/dashboard.html` straight from disk and it runs on demo data. After editing it, run `python3 make_dashboard_h.py` to regenerate `dashboard.h`.

## Board controls

| | |
|---|---|
| BTNU | recalibrate gyro (hold the cube still ~1.3 s) |
| BTNC | hold current attitude (sets the target) |
| BTNR | next DAC source: roll / light / wheel A / 1 Hz triangle |
| SW0 / SW1 | wheel A (yaw) / wheel B (roll) on |
| SW2 / SW3 | invert wheel A / B |
| SW7..4 | Kp (×16 per degree) |
| SW11..8 | Kd (×4 per °/s) |
| SW15..13 | 7-segment display: 000 roll `r`, 001 pitch `P`, 010 yaw `Y`, 011 light `L`, 100 wheel A `A`, 101 wheel B `b`, 110 target roll `t`, 111 compass `C` (angles in degrees, 0.1 steps) |
| LED0 heartbeat · LED1 MPU ok · LED2 mag ok · LED3 calibrating · LED4/5 wheels · LED6 SUN · LED7 tilt alarm · LED15..8 light | |

## What has been verified

All numbers come from logs in `docs/evidence/` made by the scripts in `tools/` (report: `docs/final/CCEN408_Report.docx`).

| | Status |
|---|---|
| Simulation | 13 self-checking testbenches PASS (`bash sim/run.sh all`, Verilator 5.055): UART, I²C reader, CORDIC, filter, PD controller, XADC path, FSMs, DAC (DA2 timing + PWM), fault monitor, CRC-8 framer, display, whole system |
| Vivado 2025.2 build | A7-100T, 25 MHz, WNS +8.16 ns, 0 critical warnings, 4.4k LUT / 2.5k FF / 18 DSP |
| XADC | 1000 samples/s (`sample_valid`, FPGA counter + ILA 1000.0 µs), 18 601 conversions/s per channel |
| DAC | 1000 updates/s, PWM 6.10 kHz; loop-back on VAUX10 and ESP32 ADC agree within 3.6 % |
| UART / CRC-8 | 0 lost frames out of 10 509 (two receivers); BTND/BTNL injection rejected; 10 host fault scenarios PASS |
| Latency | IMU sample → ESP32 frame checked: 7.32 ms median, 7.44 ms max (2002 frames) |
| MQTT | 2 Hz JSON: 242 messages, none missing, publish interval 500 ms (max 501 ms); 2 broker gaps > 1 s from Wi-Fi bunching |
| Fault detection | SW12 gyro-bias injection on the board: ACC_DISAGREE after 0.5 s, wheel off, recovers; analog-vs-digital DAC loop-back check (DAC_FAULT) |
| Sun sensor | LDR → SUN/ECLIPSE FSM; the ESP32 times sunrises/sunsets and shows the orbit position on the dashboard and in MQTT |
| Dashboard | live on the board (`docs/evidence/dashboard_live.png`) |
| Reaction wheels | both driven with the restoring sign (100 % of frames), 45–70 % duty with friction compensation, watchdog stop on JA1 pull |
| Scope evidence | ADC-based scope view (ESP32 ADC + XADC loop-back) and ILA at 25 MS/s; optional bench-scope photos per `docs/scope_checklist.md` |

Defaults (easy to change): **QMC5883P** magnetometer (`MAG_TYPE = 2`, mounted 90° to the MPU: `MAG_ROT90`), an **L9110S** motor driver on the ESP32, wheel A = yaw axis, wheel B = roll axis.
