# Super prompt: final pass (performance, better graphs, LaTeX report)

Context: CCEN408 FPGA project, repo `Digital-System-Design`, branch `final-phase`. Everything in
`docs/final_phase_prompt.md` is done (RTL, ESP32 firmware, evidence, Word report, KU slides). Deadline
Friday 2026-12-04 12:00. The board (Nexys A7 on /dev/ttyUSB*, Nano ESP32 on /dev/ttyACM0) is connected and
may be used without asking; motors are only enabled by switches the team controls.

## Rules
- Simple over clever. No new architecture, no pipelining tricks, no clock changes. Smallest change per item.
- Every number in the report comes from a log in `docs/evidence/` produced by a script in `tools/`. Never invent
  a measurement. Unverified items are stated as unverified.
- Re-run all testbenches after any RTL change (`bash sim/run.sh all`), rebuild (`vivado/build.tcl`), check
  timing (WNS > 0, no critical warnings), program the board and re-measure what changed.
- Commit after each step with a short message. Do not push. Merge into `main` at the end (fast-forward).

## Step 1: simple performance upgrade (FPGA + ESP32)
1. I²C from 100 kHz to 400 kHz (fast mode, supported by MPU6500 and QMC5883P): `I2C_HZ` in `top_cubesat`.
   If the bus is not reliable on the jumper wires, fall back to 200 kHz and say so.
2. IMU sample rate from 200 Hz to 500 Hz (`SAMPLE_HZ`): the filter constants follow the parameter
   (K_DT is computed from SAMPLE_HZ); keep the fault-monitor times in milliseconds the same (N_SET/N_CLR in
   samples = 0.2 s), keep gyro calibration about 0.5 s or longer.
3. UART from 115200 to 460800 baud (`BAUD` in the core, `FPGA_BAUD` in the sketch, the Python tools).
   Telemetry rate from 50 Hz to 100 Hz (frame every 5th IMU sample; 66 bytes take 1.43 ms, 14 % of the link).
4. Measure again on the board: frames/s, XADC/DAC rates, 10 000+ frame loss test on two receivers,
   latency histogram (expected ≈ 1.5 ms on the wire + ≈ 1.5 ms ESP32), MQTT period, resource use, WNS.
5. Report the before/after table (200 → 500 Hz IMU, 50 → 100 Hz frames, latency 7.4 ms → measured).

## Step 2: better graphs
1. ESP32 "scope": add a burst mode (Serial `B`): sample A0 at 10 kHz (10 000 samples) into RAM, then dump.
   Gives a smooth 10 kS/s trace of the DAC triangle and shows the RC ripple. Plot with a scope graticule.
2. XADC loop-back: draw it as sampled points with lines (no staircase); use the faster frame rate.
3. ILA: show several PWM periods with the duty value written on the plot.
4. One consistent style for all data plots: white background, light grid, KU blue / orange / grey,
   Arial-like font, units on every axis, short titles. Diagrams keep the flat style of `tools/diagrams.py`.

## Step 3: report in LaTeX
1. Install Tectonic in `~/tools` (no root). Write `docs/final/report/main.tex` (article, A4, 11 pt,
   2 cm margins, `graphicx`, `booktabs`, `siunitx`-free plain units, `hyperref`), figures from
   `docs/evidence/` and `docs/final/fig/`. Target 15–18 pages.
2. Same section order as the brief asks: title page, abstract, introduction and mission idea, architecture and
   partitioning, hardware setup, module interfaces, fixed point and scaling, filter/FSM/control, sun sensor and
   orbit position, telemetry contract, advanced features, verification (testbenches + waveforms), hardware
   acceptance (table with method and measured value), performance upgrade (before/after), trade-offs and
   limitations, reproducibility, contribution statement, AI-use appendix.
3. Writing style: plain student voice, first person plural ("we"), short sentences, concrete numbers.
   Remove AI patterns (stop-slop / unslop): no "not X but Y", no em dashes, no rule-of-three lists, no
   "leverage / delve / robust / seamless / crucial / pivotal", no filler adverbs, no tail participles
   (", highlighting ..."), no colon reveals. Name the actor in each sentence. Keep hedges only where a
   number is uncertain. Do not add deliberate grammar mistakes (the AI-use appendix discloses AI help).
4. Build with `tectonic main.tex`, render pages to PNG, inspect every page (overfull boxes, figure placement,
   table widths), fix, rebuild. Copy the PDF to `docs/final/CCEN408_Report.pdf` and to the Desktop folder.

## Step 4: slides and gap list
1. Update the KU deck numbers for the upgrade (latency, rates) and use the new graphs.
2. Write `docs/final/remaining_for_100.md`: what an examiner could still deduct, and what the team must do
   (bench-scope photos, wheel step test with Kd > 0 vs Kd = 0 on a hung cube, written approvals, video).
