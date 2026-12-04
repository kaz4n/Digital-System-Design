# FPGA CubeSat Attitude Platform (CCEN408 Fall 2026)

A small CubeSat demonstrator on a **Nexys A7-100T** FPGA:
- reads an **MPU6500** IMU and a **QMC5883P** magnetometer over I²C (our own controller, 390 kHz)
- reads an **LDR sun sensor** with the XADC (VAUX3) at 1000 samples/s, moving average, SUN/ECLIPSE hysteresis FSM
- estimates **roll / pitch / yaw** with a fixed-point CORDIC + complementary filter at 500 Hz
- drives an analog output (**PWM DAC** on JB1 + RC filter, Pmod DA2 driver on JC) and reads it back on VAUX10
- cross-checks the sensors (fault monitor), computes **two reaction-wheel commands** (PD) for pitch and roll
- sends a 66-byte CRC-8 frame at **100 Hz over UART 460800** to an **Arduino Nano ESP32**, which publishes **MQTT** JSON at 2 Hz,
  serves a **web dashboard**, and drives the **L9110S** motor driver from the FPGA's commands

```
 MPU6500 ──┐ I2C 390 kHz                                     UART 460800, 100 Hz         Wi-Fi
 QMC5883P ─┴─► ┌──────── Nexys A7 (Artix-7, 25 MHz) ───────┐  66-byte CRC-8 frames  ┌────────────┐ ──► MQTT broker
 LDR ─ XADC ──►│ filter → FSMs → PD control → DAC, framer   │ ─────────────────────► │ Nano ESP32 │ ──► web dashboard
 DAC loop-back◄┤ PWM DAC (JB1) / Pmod DA2 (JC)              │                        │ PWM ───────┼──► L9110S ─► 2 wheels
               └────────────────────────────────────────────┘                        └────────────┘
```
Only the sensors are wired to the FPGA. The FPGA does all the maths, including the controller; the ESP32 turns the
commands into PWM and handles the network.

The upload folder contains the [10-page illustrated report](docs/final/CCEN408_Report.pdf), the slides and the source archive. The [12-page reference edition](docs/final/CCEN408_Report_Full.pdf) adds a wiring walkthrough and an annotated UART frame. Both PDFs build from the same [editable report](docs/final/report/report_body.tex). The earlier Word draft predates the USB timing measurements.

## Folders

| Folder | Contents |
|---|---|
| `fixed point/` | fixed-point converter, multiplier, add/sub, shift (used by the filter and controller) |
| `UART Controller/` | baud generator, UART transmitter |
| `I2C/` | `i2c_master` (byte level), `sensor_reader` (MPU6500 + magnetometer, ACK/NACK checks) |
| `XADC/` | `xadc_reader` (sequencer: VAUX3 LDR + VAUX10 DAC loop-back), `light_sensor` (1 kHz `sample_valid`, moving average) |
| `Filter/` | `moving_average` (16-sample running sum) |
| `Control/` | `hysteresis_fsm` (sun/eclipse, tilt alarm), `debounce`, `rate_counter` |
| `DAC/` | `pwm_dac` (JB1), `da2_driver` (Pmod DA2 SPI on JC), `dac_source`, `dac_monitor` (loop-back check) |
| `Attitude/` | `cordic_atan2`, `attitude_filter` (complementary filter), `fault_monitor` |
| `Motor/` | `attitude_controller` (PD: wheel A = pitch, wheel B = roll) |
| `Telemetry/` | `telemetry_framer` (CRC-8, fault injection; format in [docs/telemetry_frame.md](docs/telemetry_frame.md)) |
| `Display/` | 7-segment display |
| `top/` | `top_cubesat` (pins, 25 MHz clock) + `cubesat_core` (whole design), `top_step1` (UART link test) |
| `constraints/` | Nexys A7 pin files |
| `sim/` | 15 self-checking testbenches, I²C device model, `run.sh` |
| `vivado/` | `build.tcl` (bitstream), `build_ila.tcl` / `ila_capture.tcl` (debug build) |
| `arduino/` | `cubesat_telemetry` (bridge, MQTT, dashboard, motors), `step1_uart_rx` (link test) |
| `tools/` | test harnesses (loss, latency, MQTT, fault injection, scope), figure and report generators |
| `docs/` | [how it works](docs/how_it_works.md), [hardware & wiring](docs/hardware.md), [frame format](docs/telemetry_frame.md), [MQTT](docs/mqtt.md), [scope checklist](docs/scope_checklist.md), [AI-use record](docs/ai_use_log.md), `evidence/` (all logs and figures) |

## Quick start (Ubuntu)

**1. Simulate** (Verilator ≥ 5, e.g. the oss-cad-suite release unpacked in `~/tools`):
```bash
export PATH=$HOME/tools/oss-cad-suite/bin:$PATH
bash sim/run.sh all        # 15 testbenches, each prints PASS/FAIL
bash sim/run.sh top        # integration at accelerated simulation settings
bash sim/run.sh ship       # integration at the shipped clock and interface rates
```

**2. Build and program the FPGA** (Vivado 2025.2, Nexys A7-100T):
```bash
vivado -mode batch -source vivado/build.tcl
# bitstream: vivado/build_cubesat/cubesat.runs/impl_1/top_cubesat.bit  -> program with Hardware Manager
```

**3. Wire it up:** [docs/hardware.md](docs/hardware.md). In short: JA1 → ESP32 D0, JA4 → ESP32 D2, GND ↔ GND;
JA2/JA3 → I²C SDA/SCL; JXADC → LDR divider and DAC loop-back (never above 1 V); ESP32 D9/D8 (wheel A) and D4/D5
(wheel B) → L9110S, motor supply 5 V from a separate USB module with common ground.

**4. Broker and ESP32:**
```bash
# broker on the laptop (Docker, no sudo): see docs/mqtt.md
docker run -d --name ccen408-mqtt -p 1883:1883 -v ~/mqtt/mosquitto.conf:/mosquitto/config/mosquitto.conf:ro eclipse-mosquitto:2
# firmware (arduino-cli, board core arduino:esp32 2.0.18)
arduino-cli lib install PubSubClient
cp arduino/cubesat_telemetry/secrets.example.h arduino/cubesat_telemetry/secrets.h   # Wi-Fi (2.4 GHz) + laptop IP
arduino-cli compile --fqbn arduino:esp32:nano_nora arduino/cubesat_telemetry
arduino-cli upload  --fqbn arduino:esp32:nano_nora -p /dev/ttyACM0 arduino/cubesat_telemetry
```
Dashboard: the ESP32's IP (printed on its USB serial), or join **CubeSat-FPGA** (password `cubesat123`) and open
**http://192.168.4.1**. Without hardware, open `arduino/cubesat_telemetry/dashboard.html` from disk (demo data).

**5. Reproduce the basic test** (Python 3 with `pip install pyserial paho-mqtt matplotlib`):
```bash
python3 tools/telemetry_dump.py                      # decoded frames from the FPGA (USB-UART /dev/ttyUSB1)
python3 tools/loss_test.py --seconds 30 --tag mytest # frame loss on ESP32 and laptop -> docs/evidence/mytest_*
python3 tools/mqtt_logger.py --seconds 120           # MQTT period at the broker
python3 tools/fault_inject.py                        # 10 corrupted-frame scenarios against the ESP32 parser code
```
Then cover the LDR (ECLIPSE), tilt the cube (DAC and wheels follow), press BTND/BTNL (CRC/sync errors counted and
dropped) and flip SW12 (ACC DISAGREE, wheels off): every change shows on the dashboard and in MQTT.

## Board controls

| | |
|---|---|
| BTNU | recalibrate gyro and set the level reference (cube still and flat ~1.3 s) |
| BTNC | level reference = current attitude |
| BTNR | next DAC source: roll / light / wheel A / 1 Hz triangle |
| BTND / BTNL | inject one CRC error / one sync error into the next frame |
| SW0 / SW1 | wheel A (pitch) / wheel B (roll) on |
| SW2 / SW3 | invert wheel A / B |
| SW7..4 | Kp (×16 per degree) |
| SW11..8 | Kd (×4 per °/s) |
| SW12 | inject a 50 °/s gyro bias (sensor-fusion fault test) |
| SW15..13 | 7-segment display: 000 roll `r`, 001 pitch `P`, 010 yaw `Y`, 011 light `L`, 100 wheel A `A`, 101 wheel B `b`, 110 target roll `t`, 111 compass `C` |
| LED0 heartbeat · LED1 MPU ok · LED2 mag ok · LED3 calibrating · LED4/5 wheels · LED6 SUN · LED7 tilt alarm · LED15..8 light | |

## What has been verified

All numbers come from logs in `docs/evidence/` made by the scripts in `tools/`.

| | Status |
|---|---|
| Simulation | 15 self-checking testbenches PASS (`bash sim/run.sh all`, Verilator 5.055), log in `docs/evidence/build/testbench_results.txt` |
| Vivado 2025.2 build | 25 MHz system clock (generated clock, 7176 setup endpoints): setup slack +12.10 ns, hold +0.03 ns; 4.5k LUT / 2.5k FF / 19 DSP / 0 BRAM |
| XADC | 1000 samples/s (`sample_valid`, FPGA counter + ILA 1000.0 µs) |
| DAC | 1000 updates/s, PWM 6.10 kHz; ESP32 ADC at 10 kS/s: 1 Hz triangle, Vpp 676 mV, period 1.012 s; loop-back check on VAUX10 |
| UART / CRC-8 | 0 lost at 100 Hz on both receivers (ESP32: 21 016 frames, laptop: 21 004); BTND/BTNL injection rejected; 10 host fault scenarios PASS |
| USB serial output | FPGA IMU read to host acknowledgement after the full USB line: all 100 matched probes below 10 ms, maximum upper bound 8.96 ms. Raw data in `docs/evidence/usb_latency/`. |
| Parser latency | FPGA frame latch (JA4) → ESP32 frame checked: 2.96 ms median, 7.60 ms max (21 016 frames) |
| MQTT | 2 Hz JSON over 15 min: 1801 messages, none missing, publish max 563 ms; at the broker 99.94 % of gaps ≤ 1 s (one Wi-Fi delay of 1.63 s) |
| Fault detection | SW12 gyro-bias injection: ACC_DISAGREE, wheels off, recovers; DAC loop-back check (DAC_FAULT) |
| Sun sensor | LDR → SUN/ECLIPSE FSM; the ESP32 times sunrises/sunsets and estimates phase in the simulated orbit |
| Reaction wheels | levelling: wheel A ← pitch, wheel B ← roll; closed loop in simulation (`tb_wheel_loop`); 60–80 % duty, 2 kHz PWM, 200 ms watchdog |
| Dashboard | live on the board; four states captured during the guided session (`docs/evidence/dashboard_states.png`) |
| Scope evidence | bench oscilloscope (TBS1202B): PWM DAC 163.8 µs / 6.104 kHz, motor PWM 2.000 kHz (`docs/evidence/scope/`); ADC scope view of the filtered output; ILA at 25 MS/s |
