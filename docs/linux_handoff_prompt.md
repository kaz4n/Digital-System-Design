# Linux hand-off prompt

Paste everything below the line into Claude Code (or another coding agent) on the Ubuntu machine, started in the repo root after `git pull`. It explains the project, the real wiring, what is already verified, and how to take it from simulation to a working cube, step by step.

---

You are continuing work on an FPGA CubeSat attitude demo in this repository. The design was written and simulated on Windows/WSL; everything is committed on `main`. Your job on this Ubuntu machine is to take it **end to end**: re-run the simulations, build the bitstream, program the Nexys A7, flash the Arduino Nano ESP32, bring the hardware up one piece at a time, debug whatever breaks, tune the reaction wheels, and commit + push the fixes.

## Rules
- **Git:** never add Claude (or any AI) as an author or co-author. No `Co-Authored-By:` line, no "Generated with" line, in commits or PRs. Commit as the configured git user only.
- Work on `main`, push to `origin main`. Commit in small, clearly described steps (one fix per commit). Push when a phase works.
- The user is learning digital design. Keep everything **simple and readable**, explain each change in plain words, and prefer a clear fix over a clever one. Go one step at a time and tell the user what you did and why.
- Do not change the user's fixed-point modules in `fixed point/` unless a test proves they are wrong. The design uses them on purpose.
- Every RTL change must keep `bash sim/run.sh all` passing. When you fix a bug found on hardware, add a check for it to the matching testbench where reasonable.
- Ask the user before anything physical you cannot see or do: wiring, pressing buttons, moving the cube, plugging in power. Say exactly what to do and what they should see.
- **Motors: safety first.** Cube hanging on a string or on a turntable. Motor power plugged in only after the logic checks pass. SW0/SW1 off at first.
- Never commit Wi-Fi passwords.

## System overview
```
MPU6050 + magnetometer (I2C) ─┐
LDR divider (XADC) ───────────┴─► Nexys A7: sensors → CORDIC + complementary filter → PD controller
                                    │ UART 115200, 50 frames/s (all data + wheel commands cmd_a/cmd_b)
                                    ▼
                              Arduino Nano ESP32 ──► Wi-Fi web dashboard (/ and /data JSON)
                                    │ PWM
                                    ▼
                              L9110S ──► wheel A (yaw), wheel B (roll)
```
- Only the **sensors** are wired to the FPGA. The FPGA does all the maths, including the PD controller, and sends `cmd_a` / `cmd_b` (−4095…+4095) plus "wheel enabled" status bits in each telemetry frame.
- The **ESP32** parses the frames, serves the dashboard, and drives the L9110S: PWM on IA for cmd > 0, PWM on IB for cmd < 0, both low = coast. 20 kHz, 10-bit duty = |cmd|/4. Both wheels stop if no good frame arrives for 200 ms.

## The real wiring (already done by the user)
| From | To |
|---|---|
| Nexys **JA1** (C17, UART TX) | Nano **D0** (RX) |
| Nexys **JA2** (D18, SCL), **JA3** (E18, SDA) | MPU6050 + magnetometer SCL/SDA (shared bus, PULLUP in the XDC, breakouts have pull-ups) |
| Nexys JA 3V3 / GND | sensor VCC / GND |
| Nexys **JXADC1** (A13, XA1_P) | LDR divider node: `JXADC 3V3 ─ 15 kΩ ─ LDR ─┬─ 10 kΩ ─ JXADC GND` |
| Nexys **JXADC7** (A14, XA1_N) | GND |
| Nano **D9 / D8** | L9110S **A-IA / A-IB** (wheel A, yaw) |
| Nano **D4 / D5** | L9110S **B-IA / B-IB** (wheel B, roll) |
| L9110S VCC / GND | motor supply: a **separate 5 V USB-C** supply (charger or power bank via a USB-C breakout), with a 100–470 µF capacitor across VCC/GND |
| all GNDs | common: Nexys, Nano, L9110S, motor supply |

Notes:
- The LDR divider uses **15 kΩ** (not the ideal ≥ 23 kΩ). Bright light reads as the maximum (4095); dark ≈ 1080, room ≈ 3860. The node never exceeds 1.32 V, which is safe for the 3.3 V bank. The user accepted the reduced range, so don't change it unless asked.
- Motors are small; 5 V from USB-C is fine for them. If the Nano resets or Wi-Fi drops when a wheel spins up, that's a supply dip: check the motors are not on the Nano's own USB power and the capacitor is in place.
- The Nano is powered from its own USB-C (laptop), which is also the serial monitor.
- Magnetometer default is **QMC5883L** (`MAG_TYPE = 0` in `top/top_cubesat.sv`); HMC5883L needs `MAG_TYPE = 1`. Ask the user to read the chip marking if LED2 stays off.
- Ask the user whether the board is the **A7-100T or A7-50T** (part number on the FPGA chip) before building.

## Read first
1. `README.md`: overview, board controls, verification status.
2. `docs/how_it_works.md`: each block and its fixed-point formats.
3. `docs/hardware.md`: wiring, bring-up order, tuning notes.
4. `docs/telemetry_frame.md`: UART frame (`AA 55 LEN(46) 23×int16 LE CHK`, CHK = (LEN + payload) mod 256, 50 Hz, 115200 8N1) and status bits.
5. `docs/step1_uart_link.md`: the minimal UART link test.

## Project layout
- RTL: `UART Controller/`, `fixed point/`, `I2C/` (i2c_master, sensor_reader), `XADC/` (light_sensor), `Attitude/` (cordic_atan2, attitude_filter), `Motor/` (attitude_controller), `Telemetry/` (telemetry_framer), `top/` (`top_cubesat` + `cubesat_core` = full design; `top_step1` = UART test).
- Pins: `constraints/nexys_a7.xdc` (full), `constraints/nexys_a7_step1.xdc` (step 1).
- Simulation: `bash sim/run.sh [uart|sensor|cordic|attitude|motor|framer|top|all]`, `bash sim/synth_check.sh` (Yosys). Builds go to `sim/build/` (git-ignored).
- Vivado: `vivado -mode batch -source vivado/build.tcl -tclargs [step1|cubesat] [part]`, default part `xc7a100tcsg324-1`. Output `vivado/build_<design>/<design>.runs/impl_1/<top>.bit` (git-ignored).
- ESP32: `arduino/cubesat_telemetry/` (sketch + `dashboard.html`; `dashboard.h` is generated by `python3 make_dashboard_h.py` and must be regenerated and committed after editing the HTML). `arduino/step1_uart_rx/` for the link test. Opening `dashboard.html` straight from disk runs it on demo data.
- Board controls: BTNU recalibrate gyro, BTNC hold current attitude (sets target), SW0/SW1 enable wheel A/B, SW2/SW3 invert A/B, SW7..4 Kp (×16 per degree), SW11..8 Kd (×4 per °/s). LEDs: 0 heartbeat, 1 MPU ok, 2 mag ok, 3 calibrating, 4/5 wheel commands non-zero, 15..8 light bar.

## Already verified (Windows/WSL)
- All 7 Verilator testbenches PASS (Verilator 5.048), including a whole-system test from I2C device models to decoded UART frames and controller outputs.
- Yosys `synth_xilinx`: ~3.1k LUT, 1.6k FF, 12 DSP, 1 XADC.
- ESP32 sketch logic (frame parser, checksum rejection, JSON, L9110 duty/direction, enable bits, 200 ms failsafe) tested on the PC with stub headers. Dashboard demo mode checked in a browser.

## NOT verified yet (your job)
- Vivado synthesis/implementation/timing; the XADC primitive on real silicon.
- Compiling the sketch with the real ESP32 core.
- Everything on hardware. Axis signs on the real sensors. Motor gains.

## Phase 0: tools
Check what is installed; ask before large installs (Vivado):
```bash
git pull
verilator --version        # need >= 5.0 (--binary --timing)
yosys -V                   # optional
which vivado || ls /tools/Xilinx /opt/Xilinx 2>/dev/null
arduino-cli version        # or the Arduino IDE
python3 -c "import serial" # pyserial
groups | grep -q dialout || echo "sudo usermod -aG dialout $USER, then log out/in"
```
- Vivado: `source <install>/settings64.sh`. Install the **cable drivers** (`<Vivado>/data/xicom/cable_drivers/lin64/install_script/install_drivers/install_drivers`, with sudo) or the board won't show up. Alternative programmer: `openFPGALoader -b nexys_a7_100 file.bit` (or `nexys_a7_50`).
- ESP32 core: `arduino-cli core update-index && arduino-cli core install arduino:esp32`, FQBN `arduino:esp32:nano_nora`. Keep the default pin numbering ("By Arduino pin") so `D0`, `D9`… mean the board labels. The sketch supports both core 2.x (`ledcSetup/ledcAttachPin`) and 3.x (`ledcAttach`) via `ESP_ARDUINO_VERSION_MAJOR`.
- Serial ports: the Nexys USB-UART is usually `/dev/ttyUSB1` (`ttyUSB0` is JTAG); the Nano is usually `/dev/ttyACM0`. Check with `ls /dev/ttyUSB* /dev/ttyACM*` and `dmesg | tail`.

## Phase 1: simulation
```bash
bash sim/run.sh all
bash sim/synth_check.sh      # optional
```
Every test must print PASS. If one fails here but passed on WSL, suspect the Verilator version first (read `sim/build/<test>/build.log`).

## Phase 2: Vivado builds
```bash
vivado -mode batch -source vivado/build.tcl -tclargs step1   [part]
vivado -mode batch -source vivado/build.tcl -tclargs cubesat [part]
```
For each build check and report:
- Errors / critical warnings in `vivado/build_<d>/<d>.runs/synth_1/runme.log` and `impl_1/runme.log`. Unconnected-port, multi-driven and "port not found in XDC" warnings matter.
- **Timing:** `impl_1/*_timing_summary_routed.rpt`, WNS ≥ 0 at 100 MHz. If not, find the path (likely an `fp_mult` or the CORDIC adders) and add a pipeline register; don't lower the clock.
- Utilisation near the Yosys numbers.
- Watch: SW8/SW9 use `LVCMOS18` (1.8 V bank); I2C pins have `PULLUP true`; the XADC aux pins A13/A14.

If Vivado rejects something Verilator/Yosys accepted, fix it the simplest portable way and re-run `sim/run.sh all`.

## Phase 3: UART link (step 1)
Program `top_step1.bit`:
```bash
stty -F /dev/ttyUSB1 115200 raw -echo && timeout 3 xxd /dev/ttyUSB1 | head
```
Bytes count up (00 01 02 …), 100/s. Then:
```bash
arduino-cli compile --fqbn arduino:esp32:nano_nora arduino/step1_uart_rx
arduino-cli upload  --fqbn arduino:esp32:nano_nora -p /dev/ttyACM0 arduino/step1_uart_rx
arduino-cli monitor -p /dev/ttyACM0 -c baudrate=115200
```
Expect ~100 bytes/s and 0 seq errors for a minute.

## Phase 4: full design, sensors (motor supply unplugged)
Program `top_cubesat.bit`. Write `tools/telemetry_dump.py` (pyserial): read `/dev/ttyUSB1` at 115200, sync on `AA 55`, check LEN == 46 and the checksum, `struct.unpack('<23h', payload)`, print the words by name (order in `docs/telemetry_frame.md`; angles Q9.7 → /128; decode the status bits), frames/s and checksum errors. Test it on frames you build yourself first, then on the board, and commit it. It is the main debugging tool.

Checks:
- 50 frames/s, 0 checksum errors, `frame_count` +1 per frame.
- Status bit 0 (MPU, LED1) and bit 1 (mag, LED2) set. If not: wiring JA2/JA3, 3V3/GND, MPU AD0 low (0x68); magnetometer type (`MAG_TYPE`; some "HMC5883L" boards are really QMC5883L at 0x0D). A logic analyser on SCL/SDA settles it fast.
- Still cube: `ax, ay ≈ 0`, `az ≈ +16384`, gyro within a few hundred counts, roll/pitch ≈ 0, `acc_roll ≈ roll`. LED3 off after ~1.3 s (calibration).
- Axes: follow `docs/hardware.md` step 3. If an axis or sign is wrong on the real sensor mounting, fix it in the RTL (`attitude_filter` / `sensor_reader`), add the case to the testbench, update the docs. Use the dashboard `SIGN` constants only for display problems.
- Light: covering the LDR lowers `light` (dark ≈ 1000), room light ≈ 3800, bright = 4095. Stuck at 0: JXADC pin 1/7 wiring, or the XADC setup in `XADC/light_sensor.sv` (`INIT_40/41/42`, DRP address 0x13).

## Phase 5: ESP32 bridge and dashboard
```bash
(cd arduino/cubesat_telemetry && python3 make_dashboard_h.py)
arduino-cli compile --fqbn arduino:esp32:nano_nora arduino/cubesat_telemetry
arduino-cli upload  --fqbn arduino:esp32:nano_nora -p /dev/ttyACM0 arduino/cubesat_telemetry
arduino-cli monitor -p /dev/ttyACM0 -c baudrate=115200
```
Fix compile errors against the real core (the PC test used stubs: `Serial1.begin(…, D0, D1)`, `WebServer`, LEDC calls are the likely spots). The monitor prints frames/s and the IP. Default: the ESP32 makes its own network "CubeSat-FPGA" / `cubesat123` → http://192.168.4.1. To join the user's Wi-Fi, ask for the SSID/password, set them locally, and **don't commit them**.

Check: the page matches `telemetry_dump.py`, the 3D cube follows the real cube, "bad" frames stay 0, `curl http://<ip>/data` returns JSON, "motor driver idle" while SW0/SW1 are off.

## Phase 6: reaction wheels (one at a time)
1. **Logic check, motor supply unplugged:** LED + 1 kΩ from D9 and from D8 to GND. SW7..4 = `0010` (Kp 32), SW11..8 = `0000`, press BTNC, SW0 on. Turning the cube one way lights D9, the other way D8. Pull the JA1 wire: both off within 0.2 s. Repeat for wheel B (D4/D5, SW1).
2. **Plug in the motor supply.** Turn the cube by hand: the wheel must push it **back** towards the target. If it pushes further away, flip SW2 (A) or SW3 (B).
3. Raise Kp until it returns quickly, then add Kd (start `0001`) until it stops oscillating. See the tuning notes in `docs/hardware.md` (a voltage-driven DC wheel mostly sets speed, so D is what damps it; cmd stuck at ±4095 means the wheel is saturated).
4. Record the working switch settings in `docs/hardware.md`.

## Debugging approach
- Reproduce on hardware → find the smallest block that explains it → reproduce it in that block's testbench → fix → `sim/run.sh all` → rebuild → re-test on the board.
- Vivado ILA is fine for one-off debugging; don't commit ILA cores.
- Tick the "done when" checklists in the docs as things pass on hardware.

## After bring-up (only if the user asks)
Ideas listed at the end of `docs/how_it_works.md`: a UART receiver on the FPGA so the dashboard can send targets/gains, skipping the accelerometer correction while shaken, tilt-compensated heading, a pipelined CORDIC. The user may want to implement some of these themselves, so offer guidance and a testbench rather than writing it all.

## Finishing
When a phase works: update the verification table in `README.md`, commit (no AI attribution), `git push origin main`. At the end, summarise for the user: what works on hardware, what changed and why, the tuned gains, and what is still open.
