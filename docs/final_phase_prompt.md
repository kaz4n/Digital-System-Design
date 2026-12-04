# Final-phase super prompt (CCEN408 FPGA project)

Paste everything below the line into a fresh Claude Code session started in
`/home/kaz4n/Digital-System-Design`. Written 2026-12-03 (Thursday). **Deadline: Friday 2026-12-04, 12:00 noon.**

---

## 0. Role, goal, rules

You are finishing a CCEN408 (Digital System Design) FPGA course project so it scores **100/100**. You have full access to the
hardware plugged into this laptop and to the repository. Your job, in order of priority:

1. Close every gap between the repo and the **project description** (`CCEN408_Fall_2026_FPGA_Course_Project (1).docx`
   in the repo root, read it fully first; ignore its week-by-week schedule and checkpoint dates, they are outdated).
2. Produce **evidence** for every rubric line, using hardware where possible and the alternative-evidence methods in §4
   where an oscilloscope would normally be needed (no lab access today; an oscilloscope will be available **tomorrow
   morning for sure, maybe tonight**).
3. Write the **technical report (.docx)** and a **5-minute presentation (.pptx) in the KU template**.
4. Self-grade both against the rubric with a fresh-context judge and fix gaps (§8).

Working rules:
- Read `README.md`, `docs/how_it_works.md`, `docs/hardware.md`, `docs/telemetry_frame.md` and the RTL before changing anything.
  Keep the existing style: small SystemVerilog modules, self-checking testbenches printing PASS/FAIL, plain-English docs.
- **Do not overcomplicate.** Smallest change that earns the rubric mark. No refactors of working code.
- Anything physical you cannot see (wiring, pressing buttons, tilting the board, plugging power): stop and tell the user
  exactly what to do (pin numbers, resistor values), then wait for confirmation. Never power motors without asking.
- Safety: FPGA and ESP32 I/O are 3.3 V. Nothing above 3.3 V on any FPGA/ESP32 pin; XADC input must stay ≤ 1.0 V for a
  valid reading. No motor or load on an FPGA pin. All grounds common.
- `sudo` needs a password: never ask for it in chat and never store it. Ask the user to run the command themselves with
  `! sudo apt install ...` in the prompt.
- Git: commit after each verified phase on the current branch (small, descriptive messages). **Do not push.** Do not commit
  build outputs, the `.docx` brief, or stray images in the repo root.
- If something is truly blocked on the oscilloscope, finish everything around it and leave a clearly marked slot
  (`[SCOPE CAPTURE PENDING – see docs/scope_checklist.md]`) in the report and slides. Never fabricate a measurement.
- Keep `docs/ai_use_log.md` updated as you go (required deliverable, see §7).

## 1. Environment facts (verified)

| Item | Value |
|---|---|
| Board | Digilent Nexys A7-100T (FTDI on `/dev/ttyUSB0`/`/dev/ttyUSB1`; telemetry copy on the USB-UART, usually `/dev/ttyUSB1`) |
| ESP32 | Arduino Nano ESP32 on `/dev/ttyACM0`, FQBN `arduino:esp32:nano_nora`, core 2.0.18, `~/.local/bin/arduino-cli` |
| Vivado | `/home/kaz4n/amd/2025.2/Vivado/bin/vivado` (not on PATH: `source /home/kaz4n/amd/2025.2/Vivado/settings64.sh`). Build: `vivado -mode batch -source vivado/build.tcl`. Design runs at **25 MHz** (100/4) |
| Verilator | **Not installed.** `sim/run.sh` needs Verilator ≥ 5. Distro apt packages are usually too old: prefer downloading the latest **oss-cad-suite** release tarball (no sudo; gives Verilator 5 + Yosys) into `~/tools/`. Fallback: run new testbenches in Vivado `xsim` |
| MQTT | Use a **local Mosquitto broker on this laptop** (user's choice). Ask the user to run `! sudo apt install -y mosquitto mosquitto-clients`. Fallback without sudo: `pip install amqtt` broker. Configure a listener on `0.0.0.0:1883` with `allow_anonymous true` (Mosquitto 2 only listens on localhost by default). ESP32 and laptop on the same Wi-Fi (laptop is currently on the Wi-Fi network `mona`; ask the user for the password, put it only in a git-ignored `arduino/cubesat_telemetry/secrets.h`) |
| Python | `python3`; `pyserial` present. Install what you need with `pip install --user` (`python-pptx`, `python-docx`, `matplotlib`, `paho-mqtt`) |
| LibreOffice | `soffice` available: use it to render .pptx/.docx to PDF/PNG and look at every slide/page before finishing |
| Parts on hand | Nexys A7, Nano ESP32, MPU6500, QMC5883P, LDR divider, L9110S, 2 small TT/N20 DC motors, cube/box frame, resistors 1k–10k, capacitors ~1–10 µF, jumper wires. **No** Pmod DA2, **no** oscilloscope/multimeter today |
| Motor power | **USB 5 V only.** Power the L9110S VCC from a **separate** USB source (power bank or 2nd laptop port via USB breakout/cut cable), never from the Nano/Nexys rail. Common GND. Cap PWM duty at ~70 % in firmware |
| Demo style | **Handheld**: the user holds the cube and tilts/turns it; wheels visibly react in the correct direction. No free-floating rig |

Current pin usage (`constraints/nexys_a7.xdc`): JA1 UART TX → ESP32 D0, JA2/JA3 I²C SDA/SCL, JXADC1/7 = VAUX3 (LDR),
SW0–15, BTNU, BTNC, LED0–15, 7-seg. **Free:** BTNL, BTNR, BTND, JA4/JA7–JA10, JB, JC, JD, other JXADC channels, RGB LEDs.
Check the official Nexys A7 master XDC for exact pin locations before adding any.

## 2. Rubric and current gap analysis (what you must close)

Baseline 60 (10 each) + Advanced 40. The team claims **four** advanced features equally: (1) web dashboard,
(2) sensor fusion + fault detection, (3) reaction-wheel attitude control (custom), (4) enhanced telemetry robustness.

| Rubric item | Already done | Missing → your task |
|---|---|---|
| XADC acquisition & scaling | `XADC/light_sensor.sv`, VAUX3, 12-bit, IIR, hardware readings | `sample_valid` handshake output; **tb_xadc** (step, sine, ramp, noisy 12-bit code streams); measured sample rate (≥ 500 Hz) via an FPGA counter in telemetry; scaling table (code → V → lux-ish) |
| Digital sensor (I²C) | `i2c_master`, `sensor_reader`, tb with device model, hardware readback | Waveform screenshot of one complete transaction (VCD/xsim), and an **ILA** capture on hardware (§4) |
| Pmod DA2 analog output | nothing | §3.1: DA2 SPI driver (RTL + tb, for timing marks) **and** PWM-DAC as the physical output (professor approved PWM instead of DA2), ≥ 100 Hz update, bounded 0..4095 |
| Filter + closed-loop control | complementary filter, CORDIC, PD controller, tbs | §3.2: **moving-average filter** and **threshold/hysteresis FSMs**; tb with step + noisy inputs; Q-format table |
| FPGA–ESP32 telemetry | 50-byte frame, 50 Hz, parser, 0 checksum errors | §3.3–3.4: **MQTT JSON ≥ 1/s**; 1,000-frame loss test; end-to-end latency < 10 ms measured; visible ESP32 error counter |
| Verification & practice | 8 testbenches, Vivado build, README | tb_xadc, tb_dac, tb_fsm; integration test update; reproducible build notes; contribution statement; AI-use log |
| Adv: web dashboard | 3D cube + charts on ESP32 page | must show sensor values, **control state, DAC output, comm status** (error counters, frame rate) from the live data path; verify on real board |
| Adv: sensor fusion + fault | gyro+accel+mag complementary filter | §3.5: cross-check, fault policy, **injected disagreement** demo + tb |
| Adv: reaction wheels (Phase 6) | PD in RTL, ESP32 PWM to L9110S, tb_motor | §5: mount, wire, bring-up, handheld demo, logged evidence |
| Adv: telemetry robustness | sum checksum, resync on header | §3.4: **CRC-8**, fault injection, frame-loss statistics, documented recovery |

## 3. Implementation (do in this order, verify each before moving on)

Keep the 50-byte frame layout (the brief allows extending the payload when TX, RX and report agree). Append new words at the
end of `words` in `top/cubesat_core.sv`, raise `N_WORDS`, update `docs/telemetry_frame.md`, the sketch's `Word` enum,
`tools/telemetry_dump.py` and the dashboard together. In the report, map the brief's baseline fields
(AA 55 / sequence / primary / auxiliary / status / CRC-8) onto our frame explicitly.

### 3.1 DAC path (Pmod DA2 replacement)
- `DAC/da2_driver.sv`: Pmod DA2 serial driver (SYNC low, 16 SCLK, 4 zero bits + 12 data bits MSB first, both channels,
  SCLK ≤ 30 MHz, here 12.5 MHz or slower). Input `data[11:0]` + `valid`/`ready` handshake, clamps to 0..4095. Not wired
  on hardware (no Pmod), but it earns the "correct serial timing" mark: **tb_dac** checks SYNC/SCLK/DIN timing and decoded
  words against expected values (step, ramp).
- `DAC/pwm_dac.sv`: same 12-bit interface, PWM at ~6.1 kHz (25 MHz / 4096) on a free Pmod pin (suggest **JB1**), updated
  at ≥ 100 Hz (clock-enable, not a gated clock). Count updates per second into a telemetry word.
- DAC source mux, cycled by **BTNR** (debounced, synchronized), shown on the 7-seg / RGB LED and in telemetry:
  0 = roll angle (±90° → 0..4095, saturated), 1 = filtered light, 2 = wheel A command, 3 = 1 Hz triangle test wave.
- RC filter on the PWM pin, with a divider so the loopback stays ≤ 1.0 V for the XADC (§4.1). Compute with the parts the
  user has, e.g. PWM → 22 kΩ… → node → 10 kΩ to GND, 4.7–10 µF across the 10 kΩ; check full scale < 1.0 V and the
  corner frequency (≈ 2–10 Hz is fine for a 1 Hz triangle and slow angles; state the ripple). Give the user an exact wiring list.

### 3.2 Filter and FSMs
- Moving average (power-of-two window, e.g. 8 or 16, running-sum implementation) on the XADC light samples. Keep the IIR
  only if it's still useful; document both. State Q-format, range, overflow behaviour.
- **FSM 1 (required, XADC path): Sun/Eclipse** with threshold + hysteresis on filtered light:
  ECLIPSE → SUN when light > T_HI, SUN → ECLIPSE when light < T_LO (T_LO < T_HI, set from the measured room/covered values:
  ~900 room, ~60 covered). Optional minimum dwell time. In ECLIPSE the system enters a low-power mode: wheels disabled.
  State goes to the status word, an LED, MQTT and the dashboard.
- **FSM 2: Tilt alarm** on |roll| or |pitch|: OK → ALARM above 20°, back to OK below 15°. Feeds the fault policy (§3.5).
- **tb_fsm**: step input, noisy input chattering around each threshold (assert no chatter / exact transition count), slow ramp.
  Moving-average tb: step response settles in N samples, noise variance drops.

### 3.3 MQTT on the ESP32
- Station mode joins the user's Wi-Fi (keep the soft-AP dashboard working if simple: `WIFI_AP_STA`), publish JSON at **1 Hz or
  faster** (aim 2 Hz) to topic `ccen408/cubesat/telemetry` on the laptop's Mosquitto (broker IP in `secrets.h`). Use
  `PubSubClient` (install with arduino-cli). Non-blocking: UART parsing must never stall for MQTT; reconnect with back-off.
- JSON: seq, timestamp_ms, roll, pitch, yaw, light, dac_value, dac_source, fsm states, cmd_a, cmd_b, status bits,
  frames_ok, crc_errors, lost_frames, resyncs, xadc_rate_hz, dac_rate_hz, latency_us.
- `tools/mqtt_logger.py` (paho-mqtt): subscribe, write CSV with broker-receipt timestamps, print publish period stats
  (mean/max interval → proves ≤ 1 s).

### 3.4 Telemetry robustness
- Replace the sum checksum with **CRC-8** (poly 0x07, init 0x00, over LEN + payload; document it) in `telemetry_framer.sv`,
  tb_framer, the sketch and `telemetry_dump.py`. Test vector from a known reference.
- Fault injection: **BTND** (or SW12) makes the FPGA corrupt one byte of the next frame / drop a sync byte. ESP32 must reject
  it, count it, and resynchronize on the next `AA 55`. Also a host-side injector: `tools/fault_inject.py` feeds corrupted /
  truncated / garbage streams to the parser logic (port the parser to Python or compile the C parser on the host) and shows
  recovery.
- ESP32 counters (Serial, dashboard, MQTT): frames_ok, crc_errors, header_resyncs, lost_frames (from gaps in `frame_count`).
- **1,000-frame test** (actually run ≥ 10,000 = 200 s): log via ESP32 Serial and independently via the Nexys USB-UART with
  `tools/telemetry_dump.py`; compute loss % = lost / expected. Target < 0.1 %.

### 3.5 Sensor fusion + fault detection
- Cross-checks: (a) accel-only roll/pitch vs fused roll/pitch disagreement > threshold for > N samples; (b) mag field
  magnitude outside a plausible band or mag sensor not answering → **fallback: yaw from gyro only**, flag MAG_FAULT;
  (c) |a| far from 1 g (shaking) → reduce accel weight / flag; (d) IMU not answering → wheels off, flag IMU_FAULT.
- Fault injection: a switch (e.g. **SW12**) adds a fixed offset/noise to one sensor stream inside the FPGA, so the
  disagreement is shown live; plus a tb that injects disagreement and checks flags + fallback.
- Fault flags go to status bits, MQTT and the dashboard.

### 3.6 Dashboard
Add control state (FSMs, wheel enables), DAC output + source, comm status (frame rate, CRC errors, lost frames, MQTT
connected). Regenerate `dashboard.h` with `python3 make_dashboard_h.py`. Verify on the real board (open the page,
screenshot it with live data).

### 3.7 Build + regression
Run every testbench (old and new) → all PASS; build the bitstream → timing met, no critical warnings; record WNS and
utilization (LUT/FF/DSP/BRAM) from the reports. Program the board, flash the ESP32, check everything still works before
moving on. Commit.

## 4. Evidence without an oscilloscope (alternative evidence, do all of these today)

Each oscilloscope-type requirement gets at least two independent non-scope proofs, plus a scope slot for tomorrow.

1. **XADC loopback of the PWM-DAC** (primary analog proof): RC-filtered, divided PWM output → a second JXADC channel
   (e.g. XA2 = VAUX10; check the master XDC and switch the XADC to sequencer mode for VAUX3 + VAUX10, re-measure the sample
   rate). Put the measured DAC voltage in telemetry, log it while the source is the 1 Hz triangle and while tilting
   (roll source). Plot commanded code vs measured code (should be a straight line + RC lag): linearity, gain error, ripple.
2. **ESP32 ADC as a slow scope**: the same RC node to a Nano analog pin, sample at 1–2 kHz, stream over USB, plot with
   `tools/esp32_scope.py`. Second, independent measurement of the DAC waveform.
3. **Vivado ILA (on-chip logic analyzer)**: add an ILA (via `build.tcl` / a debug core) capturing DA2 SYNC/SCLK/DIN,
   the PWM pin, the XADC `sample_valid`, an I²C transaction (SCL/SDA) and UART TX start of a frame. Capture with
   hardware manager in batch Tcl if possible, export as CSV/VCD, render waveform figures. This is real hardware timing evidence.
4. **Simulation waveforms**: VCD from tb_dac (DA2 timing), tb_sensor_reader (full I²C transaction), tb_uart (frame on the
   wire), tb_fsm. Render clean figures (GTKWave screenshot or matplotlib from the VCD) with annotations (SYNC width, SCLK
   period, bit order).
5. **Counters in telemetry**: XADC samples/s, DAC updates/s, frames/s measured by the FPGA against its own 25 MHz clock
   and logged over minutes (min/mean/max).
6. **End-to-end latency < 10 ms without a logic analyzer**: wire a free FPGA pin (e.g. **JA4**) that pulses on the
   sample used for a frame → a Nano GPIO interrupt (`micros()` timestamp). The ESP32 timestamps the moment it finishes
   parsing that frame and prints `latency_us`. Log ≥ 1,000 values → histogram (expect ≈ 4.3 ms frame time + processing).
   Cross-check with the calculation (50 bytes × 10 bits / 115200 baud = 4.34 ms).
7. **A visible analog output**: an LED + 1 kΩ on a second PWM pin shows brightness following the DAC value (demo prop).

Write `docs/scope_checklist.md` for tomorrow: a 15-minute list of exact captures (probe points, timebase, V/div, trigger):
DAC triangle on the RC node, PWM pin raw, DA2 SPI lines (if a Pmod DA2 can be borrowed: plug it into JB and capture), I²C
transaction, UART frame, latency pin vs ESP32 debug pin. Each with the file name it should be saved as and the report
figure / slide it replaces. Tonight/tomorrow the user only drops the photos in `docs/evidence/scope/` and you swap them in.

All evidence goes in `docs/evidence/` (raw logs as CSV, scripts that made each plot, the plots as PNG). Every plot must be
reproducible from a raw log by a script in `tools/`.

## 5. Phase 6: reaction wheels (handheld demo)

**Placement** (make this a proper figure for the report and slides: a 3D isometric matplotlib or clean SVG of the cube
showing MPU axes, both motors, flywheels, magnetometer, ESP32, driver, battery/USB):
- Axes come from the MPU6500 as mounted (`docs/hardware.md`): X, Y in the board plane, Z up.
- **Wheel A (yaw)**: axle **parallel to Z** (vertical). Motor fixed to the **floor of the cube, at its centre**, shaft pointing
  up, flywheel spinning horizontally (parallel to the floor).
- **Wheel B (roll)**: axle **parallel to X**. Motor fixed to the **inside of the +X or −X side wall, at mid-height, centred**,
  shaft pointing inward along X, flywheel vertical (in the Y–Z plane).
- Both wheels near the cube's centre of mass and not touching anything when spinning; motors screwed/hot-glued rigidly
  (a loose motor absorbs the reaction torque).
- Magnetometer as far as possible from both motors (opposite top corner, ≥ 5–8 cm): motor magnets corrupt the heading.
  Re-check the mag fault flags (§3.5) with the motors spinning: that is a nice live fault-detection demo.
- Use a heavy disc on each shaft (TT wheel, CD, coins on a bottle cap); geared TT motors give little reaction torque,
  which is fine for the handheld demo: the goal is visible, correct-direction response.
- Ask the user to describe or photograph their frame first, then adapt the figure to it.

**Bring-up** (follow `docs/hardware.md` "Motors, one wheel at a time"): battery/USB unplugged first, check PWM direction on
LEDs, check the 200 ms failsafe by pulling JA1, then separate USB power, Kp/Kd from the switches, invert switches.
Handheld test: press BTNC to set target, rotate by hand → wheel A spins the direction that pushes back; tilt for wheel B.
Check ECLIPSE (cover LDR) disables the wheels. Log telemetry during the test (angle error, cmd_a/cmd_b, enables) and
plot it: that is the evidence for feature 3. Record a short phone video (ask the user) for the presentation backup.

## 6. Hardware acceptance table (fill with measured numbers)

| Metric | Target | Method | Result |
|---|---|---|---|
| XADC sample rate | ≥ 500 Hz | FPGA counter + calculation from XADC clock/sequencer | |
| DAC update rate | ≥ 100 Hz | FPGA counter + ILA + loopback | |
| UART reliability | < 0.1 % loss / 1,000 frames | seq log, ≥ 10,000 frames, two receivers | |
| End-to-end latency | < 10 ms | JA4 strobe → ESP32 interrupt, histogram | |
| MQTT period | ≤ 1 s | broker-side timestamps from `mqtt_logger.py` | |
| CRC-8 | corrupted frame rejected | BTND injection + host fault injector | |
| Hysteresis | no chatter | tb_fsm + live LDR cover test log | |

## 7. Deliverables

All under `docs/final/` (keep sources that generate them in `tools/`):

1. **`CCEN408_Report.docx`** (load the `docx` skill first). Sections: title page (team placeholders), abstract;
   1 Introduction & topic (Topic B equivalent: CubeSat attitude, approved substitution of the PWM-DAC for the DA2);
   2 Architecture + system partitioning (why each thing is in FPGA vs ESP32) + top-level block diagram;
   3 Module interfaces (table: ports, handshakes, clock enables, CDC/synchronizers, reset);
   4 Fixed-point & scaling (every Q-format, saturation rule, raw → physical conversions, XADC and DAC scaling, divider maths);
   5 Filter, FSMs, PD control; 6 Telemetry contract (frame table, mapping onto the brief's baseline fields, CRC-8, MQTT JSON);
   7 Advanced features (four, each: design, verification, evidence); 8 Verification (testbench table: stimulus, checks, result;
   waveform figures); 9 Hardware acceptance results (§6 table + plots); 10 Design trade-offs & limitations (honest: PWM vs
   DA2, no scope → loopback/ILA, USB motor power, geared motors); 11 Reproducibility (build/flash/test commands);
   12 Team contribution statement (Tarek: project concept, FSMs, calculations, integration, dashboard and remaining work; Abdulaziz: UART and I²C links; Yousef: 3D CubeSat design, motor wiring and LDR). Appendix: AI-use record.
   Figures captioned and referenced. Concise: aim for 12–18 pages including figures.
2. **`CCEN408_Presentation.pptx`**, built from the KU template
   `/home/kaz4n/Downloads/Telegram Desktop/KU_ppt_template_2018(1).pptx` (load the `pptx` skill first; copy the template and use
   its own layouts: title, section, bullets, graph, table, image; keep its colours, fonts, footer with date
   "04 December 2026" and title; delete unused sample slides). **5 minutes → 7–8 slides**, one idea per slide, figures over text:
   1 Title; 2 Problem + architecture diagram; 3 FPGA pipeline (sensors → filter/FSMs → control → DAC/UART);
   4 Mixed-signal: XADC + PWM-DAC with loopback plot; 5 Telemetry: CRC-8, MQTT, robustness results;
   6 Verification + acceptance table (all targets with measured values); 7 Advanced features incl. motor placement figure
   + dashboard screenshot; 8 Live demo plan + team contributions. Speaker notes on every slide (~35–40 s each, which member
   says it). Render to PNG with `soffice` and inspect every slide: no overflow, no overlap, readable from the back of a room.
3. **`demo_script.md`**: the live demo sequence (≤ 3 min): change light (LDR cover → ECLIPSE, wheels off), tilt (roll → DAC
   voltage via loopback on dashboard, LED brightness), BTND fault injection → CRC counter, SW12 sensor fault → flag + fallback,
   MQTT messages arriving on laptop, wheels reacting in hand. Plus a fallback video plan.
4. **`docs/ai_use_log.md`**: significant prompts, AI-generated code used, how it was verified, corrections made.
5. **`docs/scope_checklist.md`** (§4) and updated README / verification table.

## 8. Self-grading loop (LLM-as-judge, do before declaring done)

Spawn **one fresh subagent** as the judge (fresh context reduces self-enhancement bias). Give it only: the brief (.docx text),
the report and slide text (exported), the evidence file list, and this rubric. Instructions to the judge:

- Act as a strict CCEN408 examiner. For each criterion: **first quote the evidence** (section/figure/file) found in the
  deliverables, then give the score, then name the single most valuable fix. No evidence quoted → score 0 for that part.
- Do not reward length or confident wording; reward measured numbers, reproducible scripts, and waveforms.
- Criteria (one aspect each): XADC (VAUX config, 12-bit, sample_valid, scaling doc, measured rate) /10; digital sensor
  (controller FSM + timeout, sim transaction waveform, hardware readback) /10; DAC (serial timing, bounding, waveform
  evidence) /10; filter + control (documented fixed-point filter, hysteresis FSM, step + noise tb) /10; telemetry (frame,
  parser, reliability, MQTT) /10; verification & practice (tbs, integration, reproducible repo, contribution statement) /10;
  each advanced feature /20 against its row in the brief; report completeness vs brief §8; slides (5-min fit, template
  compliance, clarity); acceptance table (every target measured with method).
- Edge cases: scope-pending items with two alternative evidences → partial credit, list them; claims without data → 0.
- Output JSON: per criterion {evidence[], score, max, fix}, total, top-5 fixes.

Then fix everything below full marks that can be fixed now, and run the judge once more. Report both score sheets to the user.

## 9. Order of work and time boxes (today → tomorrow 12:00)

1. (30 min) Read brief + repo, install toolchain (oss-cad-suite, pip packages; ask user for mosquitto apt), run existing tbs.
2. (2 h) §3.1–3.2 RTL + tbs → build → hardware check → commit.
3. (1.5 h) §3.3–3.4 CRC-8 + MQTT + counters → 10,000-frame test → commit.
4. (1 h) §3.5–3.6 fault detection + dashboard → commit.
5. (1.5 h) §4 evidence: loopback wiring (ask user), ESP32 scope, ILA, latency, plots → commit.
6. (1 h) §5 motors with the user → logs, figure, video → commit.
7. (2 h) §7 report + slides + demo script → render and inspect → §8 judge loop → commit.
8. Tomorrow morning: scope captures per checklist → swap in → final judge pass → export PDF copies.

If time runs short, drop in this order: ESP32-ADC scope (keep XADC loopback), ILA I²C capture (keep sim waveform),
second judge pass. Never drop: hysteresis FSM, MQTT, CRC-8, DAC tb + loopback, 1,000-frame test, latency, report, slides.

Finish with a short summary to the user: what was done, every measured number, what is still pending on the
oscilloscope, and the exact steps for tomorrow morning.
