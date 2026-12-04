#!/usr/bin/env python3
"""Build docs/final/CCEN408_Presentation.pptx from the KU template (its own layouts,
fonts, colours and footer), with figures and numbers from docs/evidence/.
    python3 tools/make_slides.py [path/to/KU_ppt_template.pptx]
13-slide talk with timed notes for all three presenters.
"""
import copy
import json
import os
import re
import sys

from PIL import Image
from pptx import Presentation
from pptx.dml.color import RGBColor
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR
from pptx.oxml.ns import qn
from pptx.util import Inches, Pt

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
EV = os.path.join(ROOT, "docs", "evidence")
FIG = os.path.join(ROOT, "docs", "final", "fig")
TEMPLATE = sys.argv[1] if len(sys.argv) > 1 else "/home/kaz4n/Downloads/Telegram Desktop/KU_ppt_template_2018(1).pptx"
OUT = os.path.join(ROOT, "docs", "final", "CCEN408_Presentation.pptx")
TITLE = "CubeSat Attitude Platform · CCEN408 FPGA Project"
DATE = "04 December 2026"
BLUE = RGBColor(0x00, 0x47, 0xBA)
GREEN = RGBColor(0x00, 0x8F, 0x55)
GREY = RGBColor(0x55, 0x55, 0x55)
RED = RGBColor(0xC0, 0x00, 0x00)
TABLE_STYLE = "{E8B1032C-EA38-4F05-BA0D-38AFFFC7BED3}"   # the template's own table style


def rd(rel):
    p = os.path.join(EV, rel)
    return open(p).read().strip() if os.path.exists(p) else None


def num(pat, text, cast=float):
    m = re.search(pat, text or "")
    return cast(m.group(1)) if m else None


loss = rd("loss10k_summary.txt")
lat = rd("latency_esp32_latency_summary.txt")
usb_result = json.loads(rd("usb_latency/usb_latency_20261204_221102_297349.json"))
mqtt = rd("mqtt_log_summary.txt")
mqtt_long = rd("mqtt_log_15min_summary.txt")
pub_max = num(r"pub max ([\d.]+) ms", mqtt_long)
broker_max = num(r"min [\d.]+ ms, max ([\d.]+) ms", mqtt_long)
loop = rd("loopback_triangle_summary.txt")
LOSS_N = num(r"of (\d+) frames", loss, int)
LOSS_L = num(r"lost (\d+)", loss, int)
LAT_MED, LAT_MAX = num(r"median ([\d.]+) ms", lat), num(r"max ([\d.]+) ms", lat)
MQ_MEAN, MQ_MAX = num(r"mean ([\d.]+) ms", mqtt), num(r"pub max ([\d.]+) ms", mqtt)
timing = rd("build/timing_summary.rpt") or ""
m = re.search(r"WNS\(ns\).*?\n.*?\n\s+(-?[\d.]+)", timing, re.S)
WNS = m.group(1) if m else "?"
NTB = (rd("build/testbench_results.txt") or "").count("PASS:")

prs = Presentation(TEMPLATE)
LAY = {l.name: l for l in prs.slide_layouts}
n_template = len(prs.slides)


def footer(slide, layout):
    """The KU layouts keep date / footer / slide number as placeholders: copy them onto the slide."""
    for ph in layout.placeholders:
        t = ph.placeholder_format.type
        if ph.placeholder_format.idx in (10, 11, 12) and str(t) in ("DATE (16)", "FOOTER (15)", "SLIDE_NUMBER (13)"):
            el = copy.deepcopy(ph._element)
            slide.shapes._spTree.append(el)
            sp = slide.shapes[-1]
            if "DATE" in str(t):
                sp.text_frame.paragraphs[0].runs[0].text = DATE if sp.text_frame.paragraphs[0].runs else None
                if not sp.text_frame.paragraphs[0].runs:
                    sp.text_frame.text = DATE
            elif "FOOTER" in str(t):
                if sp.text_frame.paragraphs[0].runs:
                    sp.text_frame.paragraphs[0].runs[0].text = TITLE
                else:
                    sp.text_frame.text = TITLE


def new(layout_name, title=None):
    lay = LAY[layout_name]
    s = prs.slides.add_slide(lay)
    if title is not None:
        s.shapes.title.text = title
    footer(s, lay)
    return s


def text(slide, x, y, w, h, paras, size=16, color=None, bold=False, align=PP_ALIGN.LEFT, anchor=MSO_ANCHOR.TOP):
    tb = slide.shapes.add_textbox(Inches(x), Inches(y), Inches(w), Inches(h))
    tf = tb.text_frame
    tf.word_wrap = True
    tf.vertical_anchor = anchor
    for i, p in enumerate(paras if isinstance(paras, list) else [paras]):
        para = tf.paragraphs[0] if i == 0 else tf.add_paragraph()
        para.alignment = align
        para.space_after = Pt(6)
        segs = p if isinstance(p, list) else [(p, {})]
        for seg in segs:
            t, o = (seg, {}) if isinstance(seg, str) else seg
            r = para.add_run()
            r.text = t
            r.font.size = Pt(o.get("size", size))
            r.font.bold = o.get("bold", bold)
            c = o.get("color", color)
            if c is not None:
                r.font.color.rgb = c
    return tb


def stat(slide, x, y, w, value, label, color=BLUE):
    text(slide, x, y, w, 0.75, value, size=30, color=color, bold=True)
    text(slide, x, y + 0.72, w, 0.7, label, size=12, color=GREY)


def pic(slide, path, x, y, w=None, h=None):
    if path and os.path.exists(path):
        return slide.shapes.add_picture(path, Inches(x), Inches(y), Inches(w) if w else None, Inches(h) if h else None)
    text(slide, x, y, w or 5, 0.6, "[PENDING: " + os.path.basename(path or "figure") + "]", size=14, color=RED, bold=True)


def note_bar(slide, x, y, w, h, msg, size=12):
    """Pale-yellow note bar (same look as the team's earlier decks)."""
    from pptx.enum.shapes import MSO_SHAPE
    shp = slide.shapes.add_shape(MSO_SHAPE.RECTANGLE, Inches(x), Inches(y), Inches(w), Inches(h))
    shp.fill.solid(); shp.fill.fore_color.rgb = RGBColor(0xFF, 0xF4, 0xD6)
    shp.line.color.rgb = RGBColor(0xC9, 0xA2, 0x27); shp.line.width = Pt(1)
    shp.shadow.inherit = False
    tf = shp.text_frame; tf.word_wrap = True
    tf.paragraphs[0].alignment = PP_ALIGN.CENTER
    r = tf.paragraphs[0].add_run(); r.text = msg
    r.font.size = Pt(size); r.font.color.rgb = RGBColor(0x1A, 0x1A, 0x1A)
    return shp


def notes(slide, s):
    slide.notes_slide.notes_text_frame.text = s


# ------------------------------------------------------------------ 1 title
s = prs.slides.add_slide(LAY["Title Slide Nega"])
s.shapes.title.text = "CubeSat Attitude Platform"
s.placeholders[1].text = "FPGA control + ESP32 telemetry · CCEN408"
s.placeholders[10].text = "04 DECEMBER 2026 · TAREK ALHAFEZ · ABDULAZIZ ALAMERI · YOUSEF ALAWADI"
notes(s, "Tarek Alhafez (~20 s): Good morning. We built a small CubeSat whose attitude is measured, filtered and "
         "controlled entirely in the Nexys A7 FPGA, with an ESP32 for Wi-Fi telemetry. Topic B equivalent: real-time "
         "attitude visualization and telemetry, plus reaction wheels.")

# ------------------------------------------------------------------ 2 problem + architecture
s = new("Title Only", "Problem and architecture")
pic(s, os.path.join(FIG, "architecture.png"), 0.95, 1.7, w=11.4)
notes(s, "Abdulaziz Alameri (~40 s): The brief asks for three layers: analog and digital I/O, a deterministic FPGA plane and "
         "an ESP32 service plane linked by UART. Left: our sensors, an MPU6500 and a magnetometer on I2C, an LDR and a "
         "DAC loop-back on two XADC channels. Blue: everything timing-critical is in the FPGA, one 25 MHz clock, all "
         "rates from clock enables. Green: the ESP32 only parses, publishes MQTT, serves the dashboard and turns the "
         "FPGA's wheel commands into motor PWM. The UART frame is the contract between them.")

# ------------------------------------------------------------------ 3 FPGA pipeline
s = new("Title Only", "FPGA pipeline: sense, filter, decide, act")
pic(s, os.path.join(FIG, "fpga_pipeline.png"), 0.75, 1.8, w=11.8)
stat(s, 0.9, 5.25, 2.9, "1000 /s", "XADC samples (sample_valid), FPGA-counted")
stat(s, 3.95, 5.25, 2.9, "16 taps", "moving average, settles in 16 ms")
stat(s, 7.0, 5.25, 2.9, f"+{WNS} ns", "timing slack at 25 MHz, no gated clocks")
stat(s, 10.05, 5.25, 2.6, f"{NTB}/{NTB}", "self-checking testbenches pass")
notes(s, "Tarek Alhafez (~40 s): Top row is the analog path: the XADC runs in sequencer mode, a 1 kHz clock enable "
         "gives a sample_valid handshake, a 16-tap running-sum moving average, then the SUN/ECLIPSE hysteresis FSM "
         "(500 / 250 counts). Bottom row: our I2C controller reads the IMU at 500 Hz in fast mode, a CORDIC plus complementary "
         "filter gives roll, pitch, yaw in Q16.16, a fault monitor cross-checks the sensors, and the PD controller "
         "makes the wheel commands. Everything is fixed point and documented in the report.")

# ------------------------------------------------------------------ 4 mixed signal
s = new("Title Only", "Mixed-signal: XADC in, DAC out")
if os.path.exists(os.path.join(EV, "loopback_triangle.png")):
    pic(s, os.path.join(EV, "scope_adc_triangle.png"), 0.75, 1.85, w=7.6)
    cap = "Loop-back on the board: measured gain 0.658 (built divider), linear r = 0.998; independent ESP32 ADC agrees within 3.6 %." if loop else ""
else:
    pic(s, os.path.join(EV, "ila", "ila_da2_pwm.png"), 0.75, 1.85, w=7.6)
    cap = "Loop-back plot PENDING wiring; shown: on-chip logic analyzer capture."
text(s, 8.65, 1.95, 4.0, 4.6, [
    [("PWM DAC ", {"bold": True}), "(approved DA2 substitute): 12-bit, 6.1 kHz, 1000 updates/s, RC output fed back to VAUX10"],
    [("Loop-back: ", {"bold": True}), "RC node → XADC VAUX10, logged in every frame"],
    [("Pmod DA2 driver ", {"bold": True}), "verified: SYNC low 2.56 µs, SCLK 160 ns, 16 bits (sim + ILA)"],
    [("BTNR ", {"bold": True}), "selects roll / light / wheel / 1 Hz triangle"],
], size=15)
note_bar(s, 0.75, 6.4, 11.9, 0.45, cap)
notes(s, "Tarek Alhafez (~40 s): We had no Pmod DA2, so the instructor approved a PWM DAC. The FPGA outputs a 12-bit PWM, "
         "an RC filter turns it into 0 to 0.825 V, and we feed that node back into a second XADC channel, so the FPGA "
         "measures its own output in every frame. That is our scope-free proof of the analog output. The DA2 SPI "
         "driver is still built and verified in simulation and with the on-chip logic analyzer.")

# ------------------------------------------------------------------ 4b sun sensor -> orbit
s = new("Title Only", "Sun sensor: where are we in the orbit?")
pic(s, os.path.join(FIG, "dashboard_orbit.png"), 0.75, 1.8, w=11.8)
text(s, 0.9, 5.35, 11.5, 1.6, [
    [("SUN / ECLIPSE ", {"bold": True, "color": BLUE}), "from the LDR through the FPGA's hysteresis FSM (500 / 250, 100 ms dwell)"],
    [("Sunrise / sunset ", {"bold": True, "color": BLUE}), "are fixed points of the orbit → period, position φ = 360° · t_since_sunrise / T, sunlit fraction"],
    [("Eclipse = low-power mode: ", {"bold": True, "color": BLUE}), "the FPGA switches the reaction wheels off (real LEO: 92 min orbit, ~36 min eclipse)"],
], size=14)
notes(s, "Yousef Alawadi (~30 s): The light sensor is our sun sensor. The FPGA turns the light level into SUN or ECLIPSE "
         "with hysteresis, so a passing shadow cannot fake a sunrise. Once per orbit a satellite crosses the Earth's shadow, "
         "so sunrise and sunset are fixed points: the ESP32 times them, gets the orbit period and draws where we are "
         "relative to the Sun. In the demo, covering the sensor is the Earth's shadow, and in eclipse the wheels switch off.")

# ------------------------------------------------------------------ 5 telemetry
s = new("Title Only", "Telemetry: CRC-8, resync, MQTT")
stat(s, 0.9, 1.95, 3.6, f"{LOSS_L} / {LOSS_N:,}" if LOSS_N else "PENDING", "frames lost on ESP32 in 210 s", GREEN)
stat(s, 0.9, 3.35, 3.6, "19 / 19", "injected bad frames rejected on the board (BTND/BTNL)", GREEN)
stat(s, 0.9, 4.75, 3.6, f"{MQ_MEAN:.0f} ms" if MQ_MEAN else "2 Hz", "MQTT publish interval" + (f" (max {MQ_MAX:.0f} ms)" if MQ_MAX else " (broker log PENDING)"), GREEN)
pic(s, os.path.join(EV, "ila", "ila_uart.png"), 4.8, 2.0, w=7.8)
text(s, 4.8, 4.0, 7.8, 2.6, [
    [("Frame: ", {"bold": True}), "AA 55 · LEN 62 · 31 words · CRC-8 (poly 0x07), 66 bytes, 100 Hz at 460800 baud"],
    [("Fault injection: ", {"bold": True}), "BTND corrupts a payload byte, BTNL a sync byte → ESP32 rejects, counts, resyncs on the next AA 55"],
    [("Latency: ", {"bold": True}), (f"median {LAT_MED:.2f} ms, max {LAT_MAX:.2f} ms (target < 10 ms)" if LAT_MED else "JA4 strobe → ESP32 interrupt, PENDING wire")],
], size=14)
notes(s, "Abdulaziz Alameri (~40 s): The frame keeps the brief's AA 55 header and adds LEN and a CRC-8. The ESP32 parser "
         "runs in its own task so MQTT can never stall it; after any bad frame it re-scans and locks onto the next "
         "header. We injected faults three ways: buttons on the FPGA, testbenches, and a host program that feeds the "
         "real parser code corrupted streams. Over 10,500 frames on two independent receivers we lost none.")

# ------------------------------------------------------------------ 6 verification + acceptance
s = new("Title Only", "Verification and acceptance targets")
rows = [
    ("Metric", "Target", "Measured", "Method"),
    ("XADC sample rate", "≥ 500 Hz", "1000 Hz", "FPGA counter + ILA (1000.0 µs)"),
    ("DAC update rate", "≥ 100 Hz", "1000 Hz", "FPGA counter + ILA"),
    ("UART reliability", "< 0.1 % loss", f"{LOSS_L} / {LOSS_N}" if LOSS_N else "PENDING", "ESP32 frame counter"),
    ("USB output latency", "< 10 ms", f"≤ {usb_result['maximum_bound_ms']:.2f} ms", "100 host ACKs"),
    ("MQTT period", "≤ 1 s", f"{pub_max:.0f} ms max" if pub_max else "PENDING", f"15 min; broker max {broker_max / 1000:.2f} s" if broker_max else "PENDING"),
    ("CRC-8 rejection", "corrupt frame rejected", "yes", "BTND/BTNL, tb_top, host injector"),
    ("Hysteresis", "no chatter", "1 vs 964 toggles", "tb_fsm noise test"),
    ("DAC waveform", "scope evidence", "PWM 6.104 kHz on the bench scope; filtered Vpp 0.676 V, 1.012 s", "TBS1202B scope + ESP32 ADC 10 kS/s"),
]
tbl = s.shapes.add_table(len(rows), 4, Inches(0.9), Inches(1.95), Inches(7.4), Inches(4.2)).table
tbl._tbl.tblPr.find(qn("a:tableStyleId")).text = TABLE_STYLE
for c, w in enumerate([2.2, 1.7, 1.6, 1.9]):
    tbl.columns[c].width = Inches(w)
for r, row in enumerate(rows):
    for c, v in enumerate(row):
        cell = tbl.cell(r, c)
        cell.text = v
        p = cell.text_frame.paragraphs[0]
        p.runs[0].font.size = Pt(13 if r else 13)
        p.runs[0].font.bold = r == 0
        if "PENDING" in v:
            p.runs[0].font.color.rgb = RED
            p.runs[0].font.bold = True
text(s, 8.7, 1.95, 3.9, 4.3, [
    [(f"{NTB} testbenches", {"bold": True, "color": BLUE}), ": XADC code streams (step, sine, ramp, noise), DAC timing model, FSM chatter, fault policy, CRC vs Python, whole system"],
    [("On-chip logic analyzer", {"bold": True, "color": BLUE}), ": real I²C transaction, DA2 SPI, PWM, UART on the board"],
    [("Every number", {"bold": True, "color": BLUE}), " reproducible from a log + script in the repo"],
], size=14)
notes(s, "Tarek Alhafez (~35 s): Left, every acceptance target from the brief with its measured value and method. "
         "All rates are counted by the FPGA against its own clock and confirmed with the integrated logic analyzer. "
         "Right: our verification. Each module has a self-checking testbench; the system test drives the whole design "
         "with I2C device models and decodes the frames exactly like the ESP32 does.")

# ------------------------------------------------------------------ 7 advanced features
s = new("Title Only", "Advanced features")
pic(s, os.path.join(FIG, "setup_1.jpg"), 0.75, 1.75, h=4.85)
pic(s, os.path.join(EV, "motor_test.png"), 8.3, 4.95, w=4.3) if os.path.exists(os.path.join(EV, "motor_test.png")) else None
dash = os.path.join(EV, "dashboard_live.png") if os.path.exists(os.path.join(EV, "dashboard_live.png")) else os.path.join(FIG, "dashboard_demo.png")
pic(s, dash, 4.6, 1.75, h=4.85)
text(s, 8.3, 1.75, 4.4, 3.2, [
    [("1 Web dashboard: ", {"bold": True, "color": BLUE}), "sensors, FSM states, DAC, link status, live"],
    [("2 Fusion + faults: ", {"bold": True, "color": BLUE}), "accel/gyro/mag + analog loop-back vs DAC code; SW12 injection → wheels off"],
    [("3 Reaction wheels: ", {"bold": True, "color": BLUE}), "FPGA PD law, 200 ms watchdog, eclipse = off"],
    [("4 Robust telemetry: ", {"bold": True, "color": BLUE}), "CRC-8, resync, injection, loss statistics"],
], size=13)
notes(s, "Tarek Alhafez (~40 s): We implemented four advanced features. The dashboard shows live sensor values, control state, "
         "DAC output and communication status, all from the data path. Sensor fusion cross-checks accelerometer, gyro "
         "and magnetometer; flipping SW12 injects a gyro bias, the monitor flags the disagreement and the wheels stop. "
         "The reaction wheels: wheel A on the -Y wall for pitch, wheel B on the +X wall for roll; together they push the cube back to flat, magnetometer far from "
         "both motors. Fourth, the telemetry robustness you saw on the previous slides.")

# ------------------------------------------------------------------ 7b reaction wheels explained
s = new("Title Only", "Reaction wheels: how they turn a satellite")
pic(s, os.path.join(FIG, "rw_torque.png"), 0.75, 1.95, w=4.8)
pic(s, os.path.join(FIG, "rw_satellite.png"), 1.45, 4.75, h=2.2)
pic(s, os.path.join(EV, "sim", "wheel_loop.png"), 6.3, 1.95, w=6.1)
note_bar(s, 6.3, 6.0, 6.1, 0.85, "Momentum: J_b·ω_b + J_w·ω_w = const. The wheel speeds up to turn the cube "
         "and slows down to stop it. Simulation with our RTL controller: Kd cuts the overshoot to a third (0.81° → 0.27°).", size=11)
notes(s, "Yousef Alawadi (~30 s): A satellite has nothing to push against, so it turns by spinning a wheel the other "
         "way. When the motor accelerates the flywheel, the same torque acts on the body in the opposite direction; "
         "total angular momentum stays constant. To turn and stop, the wheel speeds up and then slows down, which you "
         "see on the right: our real Verilog PD controller in a simulated cube. P alone already returns the cube; the D "
         "term from the gyro reduces the overshoot caused by the motor lag. On the board we show the direction of the "
         "response in hand.")

# ------------------------------------------------------------------ Tarek's oscilloscope evidence
# The scope photos establish shape and timing. The independent ADC log supplies amplitude.
scope_slides = [
    (
        'From PWM pulses to a triangle wave',
        [
            ('FPGA output', 'scope/scope_pwm_dac_mid.jpg', 'The carrier repeats every 163.8 µs.'),
            ('After the RC filter', 'scope/scope_dac_triangle.jpg', 'The filtered output follows the 1 Hz triangle command.'),
        ],
        'The scope shows the shape. An independent ADC measured 0.676 V peak to peak.',
    ),
    (
        'How the cube recognizes eclipse',
        [
            ('Light at the sensor', 'scope/scope_ldr_steps.jpg', 'Covering and uncovering the LDR changes its voltage.'),
            ('Decision inside the FPGA', 'ldr_cover.png', 'The lower trace shows when the FPGA selected SUN or ECLIPSE.'),
        ],
        'In 60 seconds, the raw signal crossed 500 counts 86 times. The controller changed state 8 times.',
    ),
    (
        'How a tilt reaches the motor',
        [
            ('At the motor driver', 'scope/scope_motor_pwm.jpg', 'The oscilloscope measured the 2.000 kHz motor PWM.'),
            ('During a hand tilt', 'motor_test.png', 'Upper trace: pitch error and wheel A command. Lower: roll and wheel B.'),
        ],
        'Each wheel command had the restoring sign in all 3,994 enabled frames for that axis.',
    ),
]
for title, panels, conclusion in scope_slides:
    s = new("Title Only", title)
    for x, (label, filename, caption) in zip((0.8, 6.87), panels):
        text(s, x, 1.72, 5.7, 0.47, label, size=19, color=BLUE, bold=True)
        path = os.path.join(EV, filename)
        with Image.open(path) as photo:
            width, height = photo.size
        scale = min(5.64 / width, 2.98 / height)
        w, h = width * scale, height * scale
        pic(s, path, x + (5.64 - w) / 2, 2.30 + (2.98 - h) / 2, w=w, h=h)
        text(s, x, 5.42, 5.68, 0.79, caption, size=15)
    note_bar(s, 0.82, 6.43, 11.73, 0.53, conclusion, size=14)

# ------------------------------------------------------------------ 8 demo + team
s = new("Title Only", "Live demo and team contributions")
text(s, 0.9, 1.9, 6.2, 4.8, [
    [("Working-system demonstration", {"bold": True, "color": BLUE, "size": 18})],
    "1  MQTT messages + dashboard live, 100 frames/s",
    "2  BTNR → DAC follows roll; LED brightness",
    "3  Cover the LDR → ECLIPSE, wheels off",
    "4  BTND / BTNL → CRC and header error counters",
    "5  SW12 → ACC DISAGREE, wheels off",
    *(["6  Wheels react to hand rotation; pull JA1 → stop"] if os.path.exists(os.path.join(EV, "motor_test_summary.txt")) else []),
], size=15)
text(s, 7.4, 1.9, 5.2, 4.8, [
    [("Team", {"bold": True, "color": BLUE, "size": 18})],
    [("Tarek Alhafez ", {"bold": True}), "Project concept, calculations, FSMs, integration, ESP32 and dashboard"],
    [("Abdulaziz Alameri ", {"bold": True}), "FPGA–ESP32 UART link and sensor-to-FPGA I²C interface"],
    [("Yousef Alawadi ", {"bold": True}), "3D CubeSat design, motor wiring and LDR subsystem"],
], size=15)
notes(s, "Tarek Alhafez (~30 s): Now the live demo, following our demo script: telemetry and MQTT, the DAC following the "
         "angle, the eclipse FSM, injected CRC and sensor faults, and the wheels reacting in hand. Each of us will "
         "explain our part. Tarek will cover the system design, calculations, FSMs, integration and dashboard. Abdulaziz will cover the UART and I²C connections. Yousef will show the cube design, motor wiring and LDR.")

# Apply the timed narration shared by the three presenters.
script_path = os.path.join(ROOT, "docs", "final", "presentation_video_script.md")
with open(script_path, encoding="utf-8") as script:
    sections = re.split(r"(?m)^### ", script.read())[1:]
content_slides = list(prs.slides)[n_template:]
if len(sections) != len(content_slides):
    raise ValueError("Each slide must have one timed narration section")
for slide, section in zip(content_slides, sections):
    notes(slide, section.strip().replace("> ", "").replace("*", ""))

# ------------------------------------------------------------------ drop the template's sample slides
sld = prs.slides._sldIdLst
for sid in list(sld)[:n_template]:
    prs.part.drop_rel(sid.get(qn("r:id")))
    sld.remove(sid)
prs.save(OUT)
print("wrote", os.path.relpath(OUT, ROOT), len(prs.slides), "slides")
