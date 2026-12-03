# What is left for 100/100 (state on 4 Dec 2026, 01:30)

Two fresh-context judge passes scored the project 88 and 83 (the second judge was stricter and asked for things
outside the brief's wording). Most of their points are fixed. Open points, biggest first:

| # | Gap | Marks at risk | What the team does | Time |
|---|---|---|---|---|
| 1 | Reaction wheels: no measured closed-loop response | up to ~8 of the custom feature | Hang the cube on a string (or set it on a lazy-susan / turntable). SW0 on, Kp switch 8, BTNC, push it 20° and let go. Log with `python3 tools/frame_log.py motor --seconds 30` once with Kd = 0 (SW11..8 = 0000) and once with Kd = 2 (0010). Claude plots both and adds "settles in X s, overshoot Y°". | 15 min |
| 2 | Bench oscilloscope | 1–3 of the DAC line | `docs/scope_checklist.md` items 1, 2, 6 (DAC triangle, PWM pin, UART + strobe). Save photos in `docs/evidence/scope/`; run `python3 tools/make_report.py` / rebuild LaTeX. The ADC-based scope view already covers it partly. | 15 min |
| 3 | Approvals only stated, not shown | could cost a feature if an examiner disallows it | Put a screenshot of the instructor's approval (email, chat, Moodle) of the PWM DAC, the external sensors (MPU6500/QMC5883P instead of the on-board ADXL362) and the custom feature in `docs/approvals/`. | 5 min |
| 4 | MQTT period measured before the speed-up | small | Put the laptop and the ESP32 on the same Wi-Fi (`mona`, or give Claude the new password) and run `python3 tools/mqtt_logger.py --seconds 120`. The publish logic did not change, so the result should stay at ≤ 0.85 s. | 3 min |
| 5 | Oral defense | individual marks | The AI-use log says the assistant wrote most of the final-phase RTL. Each member must be able to explain their blocks (see §14 of the report) and answer "why is this in the FPGA and not the ESP32". Go through `docs/how_it_works.md` together once. | 45 min |
| 6 | Video | demo marks | Follow `docs/final/demo_script.md`; record the dashboard and the cube in one take; show the LDR cover (SUN/ECLIPSE + orbit view), SW12 fault, BTND/BTNL counters, the wheels reacting. | 30 min |
| 7 | Week-9 proposal in the repo | small (report completeness) | If the team has the proposal file, add it to `docs/`. | 2 min |
| 8 | MAG_FAULT on hardware (optional) | small | Bring a magnet near the QMC5883P while `python3 tools/frame_log.py fusion --seconds 20` runs. | 3 min |

Already done and measured (no action): XADC 1000 S/s, DAC 1000 updates/s, 0 / 21 016 lost frames (two receivers),
latency 2.96 ms median / 7.60 ms max, MQTT ≤ 852 ms, CRC-8 19/19 on the board, hysteresis board test, SW12 fusion
test, analog-vs-digital DAC check (sim), wheel command signs and watchdog, 13/13 testbenches, ILA captures,
10 kS/s ADC scope view, sun-sensor orbit view, LaTeX report (19 pages) and KU slides.
