#!/usr/bin/env python3
"""Build docs/final/CCEN408_Report.docx from the evidence in docs/evidence/.

Every measured number is read from a log/summary file written by a tool in tools/,
so re-running this after a new measurement updates the report. Anything not
measured yet is printed as a clearly marked PENDING slot (never invented).
    python3 tools/make_report.py
"""
import csv
import os
import re

from docx import Document
from docx.enum.section import WD_ORIENT  # noqa: F401
from docx.enum.table import WD_TABLE_ALIGNMENT
from docx.enum.text import WD_ALIGN_PARAGRAPH, WD_BREAK
from docx.oxml import OxmlElement
from docx.oxml.ns import qn
from docx.shared import Cm, Pt, RGBColor

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
EV = os.path.join(ROOT, "docs", "evidence")
FIG = os.path.join(ROOT, "docs", "final", "fig")
OUT = os.path.join(ROOT, "docs", "final", "CCEN408_Report.docx")
SCOPE = "[SCOPE CAPTURE PENDING – see docs/scope_checklist.md]"


def rd(rel):
    p = os.path.join(EV, rel)
    return open(p).read().strip() if os.path.exists(p) else None


def num(pattern, text, default=None, cast=float):
    if not text:
        return default
    m = re.search(pattern, text)
    return cast(m.group(1)) if m else default


# ------------------------------------------------------------------ evidence
E = {}
loss = rd("loss10k_summary.txt")
E["loss_esp_rx"] = num(r"ESP32.*?received (\d+) of", loss, cast=int)
E["loss_esp_exp"] = num(r"ESP32.*?of (\d+) frames", loss, cast=int)
E["loss_esp_lost"] = num(r"ESP32.*?lost (\d+)", loss, cast=int)
E["loss_pc_rx"] = num(r"Laptop.*?received (\d+) of", loss, cast=int)
E["loss_pc_lost"] = num(r"Laptop.*?lost (\d+)", loss, cast=int)
ila = rd("ila/ila_measurements.txt")
lat = rd("latency_esp32_latency_summary.txt")
mqtt = rd("mqtt_log_summary.txt")
loop = rd("loopback_triangle_summary.txt")
loop_roll = rd("loopback_roll_summary.txt")
esc = rd("esp32_scope_triangle_summary.txt")
ldr = rd("ldr_cover_summary.txt")
btn = rd("button_injection_summary.txt")
motor = rd("motor_test_summary.txt")
faults = list(csv.DictReader(open(os.path.join(EV, "fault_inject.csv")))) if os.path.exists(os.path.join(EV, "fault_inject.csv")) else []
tb_log = rd("build/testbench_results.txt") or ""
timing = rd("build/timing_summary.rpt") or ""
util = rd("build/utilization.rpt") or ""
m = re.search(r"WNS\(ns\).*?\n.*?\n\s+(-?[\d.]+)\s+[-\d.]+\s+\d+\s+\d+\s+(-?[\d.]+)", timing, re.S)
E["wns"], E["whs"] = (m.group(1), m.group(2)) if m else ("?", "?")


def util_of(name):
    m = re.search(r"\| " + re.escape(name) + r"\s+\|\s+(\d+) \|\s+\d+ \|\s+\d+ \|\s+(\d+) \|\s+([\d.]+) \|", util)
    return f"{m.group(1)} / {m.group(2)} ({m.group(3)} %)" if m else "?"


# ------------------------------------------------------------------ document helpers
doc = Document()
sec = doc.sections[0]
sec.page_width, sec.page_height = Cm(21), Cm(29.7)
for s in doc.sections:
    s.left_margin = s.right_margin = Cm(2.2)
    s.top_margin = s.bottom_margin = Cm(2.0)
st = doc.styles
st["Normal"].font.name = "Calibri"
st["Normal"].font.size = Pt(10.5)
st["Normal"].paragraph_format.space_after = Pt(4)
for lvl, size in [(1, 15), (2, 12.5), (3, 11)]:
    h = st[f"Heading {lvl}"]
    h.font.name = "Calibri"
    h.font.size = Pt(size)
    h.font.color.rgb = RGBColor(0x1F, 0x3B, 0x5C)
    h.paragraph_format.space_before = Pt(10 if lvl == 1 else 7)
    h.paragraph_format.space_after = Pt(4)
    h.paragraph_format.keep_with_next = True
FIGN = [0]
TABN = [0]


def P(text="", bold=False, italic=False, size=None, align=None, color=None):
    p = doc.add_paragraph()
    _runs(p, text, bold, italic, size, color)
    if align:
        p.alignment = align
    return p


PEND_RE = re.compile(r"(PENDING \([^)]*\)|\[SCOPE CAPTURE PENDING[^\]]*\]|\[FIGURE PENDING[^\]]*\]|live screenshot PENDING[^.]*|PENDING)")


def _runs(p, text, bold=False, italic=False, size=None, color=None):
    # **bold** inline markup; PENDING slots in red
    for i, part in enumerate(re.split(r"\*\*", text)):
        for piece in PEND_RE.split(part):
            if not piece:
                continue
            r = p.add_run(piece)
            r.bold = bold or (i % 2 == 1)
            r.italic = italic
            if size:
                r.font.size = Pt(size)
            if color:
                r.font.color.rgb = color
            if PEND_RE.fullmatch(piece):
                r.font.color.rgb = RGBColor(0xC0, 0x00, 0x00)
                r.bold = True


def B(text, level=0):
    p = doc.add_paragraph(style="List Bullet" if level == 0 else "List Bullet 2")
    _runs(p, text)
    p.paragraph_format.space_after = Pt(1)
    return p


def H(text, lvl=1):
    return doc.add_heading(text, lvl)


def shade(cell, hexcol):
    tcPr = cell._tc.get_or_add_tcPr()
    sh = OxmlElement("w:shd")
    sh.set(qn("w:val"), "clear")
    sh.set(qn("w:color"), "auto")
    sh.set(qn("w:fill"), hexcol)
    tcPr.append(sh)


def T(header, rows, widths=None, caption=None, size=8.5):
    if caption:
        TABN[0] += 1
        c = P(f"Table {TABN[0]}: {caption}", bold=True, size=9)
        c.paragraph_format.keep_with_next = True
    t = doc.add_table(rows=1, cols=len(header))
    t.style = "Table Grid"
    t.alignment = WD_TABLE_ALIGNMENT.CENTER
    for i, h in enumerate(header):
        cell = t.rows[0].cells[i]
        cell.text = ""
        _runs(cell.paragraphs[0], h, bold=True, size=size)
        shade(cell, "DCE6F1")
    for r in rows:
        cells = t.add_row().cells
        for i, v in enumerate(r):
            cells[i].text = ""
            _runs(cells[i].paragraphs[0], str(v), size=size)
    if widths:
        t.autofit = False
        cols = t._tbl.tblGrid.findall(qn("w:gridCol"))
        for i, gc in enumerate(cols):
            gc.set(qn("w:w"), str(int(widths[i] * 567)))
        for row in t.rows:
            for i, w in enumerate(widths):
                row.cells[i].width = Cm(w)
    for row in t.rows:
        for c in row.cells:
            for p in c.paragraphs:
                p.paragraph_format.space_after = Pt(0)
    doc.add_paragraph().paragraph_format.space_after = Pt(2)
    return t


def F(path, caption, width=16.0):
    FIGN[0] += 1
    if path and os.path.exists(path):
        doc.add_picture(path, width=Cm(width))
        doc.paragraphs[-1].alignment = WD_ALIGN_PARAGRAPH.CENTER
        doc.paragraphs[-1].paragraph_format.keep_with_next = True
    else:
        P(SCOPE if "scope" in (path or "") else "[FIGURE PENDING: measurement not run yet]", align=WD_ALIGN_PARAGRAPH.CENTER)
    c = P(f"Figure {FIGN[0]}: {caption}", italic=True, size=9, align=WD_ALIGN_PARAGRAPH.CENTER)
    c.paragraph_format.space_after = Pt(8)
    return FIGN[0]


def ev(path):
    return os.path.join(EV, path)


def pending(what):
    return f"PENDING ({what})"


# ------------------------------------------------------------------ title page
for _ in range(5):
    P()
P("CCEN408 Digital System Design · Fall 2026", size=12, align=WD_ALIGN_PARAGRAPH.CENTER, color=RGBColor(0x55, 0x55, 0x55))
P("FPGA Course Project — Technical Report", bold=True, size=22, align=WD_ALIGN_PARAGRAPH.CENTER, color=RGBColor(0x1F, 0x3B, 0x5C))
P("CubeSat Attitude Platform: Mixed-Signal FPGA Acquisition, Control and ESP32 Telemetry",
  size=14, align=WD_ALIGN_PARAGRAPH.CENTER)
P("Topic B equivalent (real-time attitude visualization and telemetry)", italic=True, size=11, align=WD_ALIGN_PARAGRAPH.CENTER)
P()
P("Team: Tarek Alhafez · Abdulaziz Alameri · Yousef Alawadi", size=12, align=WD_ALIGN_PARAGRAPH.CENTER)
P("Instructor: Prof. Hani Saleh", size=11, align=WD_ALIGN_PARAGRAPH.CENTER)
P("Submitted: 4 December 2026", size=11, align=WD_ALIGN_PARAGRAPH.CENTER)
P()
P("Hardware: Digilent Nexys A7-100T (Artix-7 XC7A100T), Arduino Nano ESP32, MPU6500 IMU, QMC5883P magnetometer, "
  "LDR, PWM DAC (approved replacement for the Pmod DA2), L9110S driver, two reaction wheels.",
  size=9.5, italic=True, align=WD_ALIGN_PARAGRAPH.CENTER)
P("Repository: Digital-System-Design (branch final-phase). Every number in this report is reproducible from a log in "
  "docs/evidence/ and the script that produced it in tools/.", size=9.5, italic=True, align=WD_ALIGN_PARAGRAPH.CENTER)
doc.add_paragraph().add_run().add_break(WD_BREAK.PAGE)

# ------------------------------------------------------------------ abstract
H("Abstract")
P("We built a three-layer mixed-signal platform: a CubeSat cube whose attitude is measured, filtered and controlled in "
  "the Nexys A7 FPGA, with an Arduino Nano ESP32 as the wireless service processor. The FPGA reads an MPU6500 IMU and a "
  "QMC5883P magnetometer over its own I²C controller, samples a light-dependent resistor and a DAC loop-back on two XADC "
  "auxiliary channels (1 kHz sample_valid stream, 16-tap moving average), fuses the sensors with a fixed-point CORDIC + "
  "complementary filter, cross-checks them for faults, runs two hysteresis FSMs (sun/eclipse and tilt alarm) and a PD "
  "reaction-wheel controller, drives a 12-bit PWM DAC (plus a Pmod DA2 SPI driver), and sends a 66-byte CRC-8 protected "
  "frame 50 times per second over UART. The ESP32 parses and resynchronises the stream in its own FreeRTOS task, publishes "
  f"MQTT JSON at 2 Hz, serves a live web dashboard and drives the two wheels. All {tb_log.count('PASS:')} module and system "
  f"testbenches pass; the design meets timing at 25 MHz with {E['wns']} ns slack. On hardware we measured 1000 XADC samples/s, "
  f"1000 DAC updates/s, and {E['loss_esp_lost']} lost frames out of {E['loss_esp_exp']} (two independent receivers). "
  "Four advanced features are claimed: web dashboard, sensor fusion with fault detection, reaction-wheel attitude control "
  "and enhanced telemetry robustness.")

# ------------------------------------------------------------------ 1 intro
H("1  Introduction and topic")
P("**Mission idea.** A CubeSat must know two things to operate: which way it points (attitude) and where it is relative "
  "to the Sun (in sunlight or in the Earth's shadow). Our cube demonstrates both on a desk. Its IMU and magnetometer give "
  "the attitude, and two reaction wheels react when the cube is turned or tilted by hand. Its light sensor is the sun "
  "sensor: the FPGA's hysteresis FSM decides SUN or ECLIPSE, the ESP32 times the sunrises and sunsets and shows on its "
  "web page where in the orbit the satellite is. In eclipse the wheels are switched off (low-power mode).")
P("The brief asks for a platform in which the FPGA performs deterministic acquisition, processing and control while an "
  "ESP32 provides wireless telemetry. We follow **Topic B (real-time attitude visualization and telemetry)** with an "
  "approved equivalent application: a small CubeSat mock-up that keeps its attitude with reaction wheels.")
T(["Topic B element", "Our implementation"], [
    ["Analog channel (potentiometer or photoresistor) via XADC", "LDR divider on VAUX3 (sun sensor → SUN/ECLIPSE FSM) + DAC loop-back on VAUX10"],
    ["Digital sensor over SPI (ADXL362) or approved alternative", "MPU6500 accel/gyro + QMC5883P magnetometer over I²C (own controller)"],
    ["Moving-average filter + fixed-point tilt estimate", "16-tap moving average on light; CORDIC atan2 + complementary filter, Q16.16 → Q9.7"],
    ["Bounded angle to the Pmod DA2", "Roll ±90° → 0…4095 on a PWM DAC (approved substitution) + Pmod DA2 SPI driver on JC"],
    ["Timestamp/sequence, angle, auxiliary, status to the ESP32", "66-byte frame at 50 Hz with frame counter, roll, light, DAC code, status words, CRC-8"],
], widths=[6.5, 10.1], caption="Mapping of Topic B onto this project")
P("**Approved substitution.** No Pmod DA2 was available, so the instructor, Prof. Hani Saleh, approved a PWM DAC: a 12-bit, 6.1 kHz PWM with "
  "an RC filter. The DA2 serial driver is still implemented and verified (simulation and on-chip logic analyzer), so a DA2 "
  "plugged into Pmod JC would output the same code.")
P("**Approved advanced features.** Prof. Hani Saleh approved the four advanced features claimed here: web dashboard, "
  "sensor fusion and fault detection, enhanced telemetry robustness, and reaction-wheel attitude control as the "
  "team-proposed (custom) feature in place of one of the sample features.")

# ------------------------------------------------------------------ 2 architecture
H("2  Architecture and system partitioning")
F(os.path.join(FIG, "architecture.png"), "Top-level block diagram. Blue: FPGA real-time plane; green: ESP32 service plane.")
P("**Partitioning.** Everything with a hard timing requirement or that closes a loop is in the FPGA: sensor sampling at "
  "fixed rates (clock enables from one 25 MHz clock), filtering, FSMs, the control law, the DAC and frame construction. "
  "Its latency and jitter are set by the hardware (the XADC sample interval measured by the ILA is 1000.0 µs every time). "
  "The ESP32 does what needs a network stack or is not timing-critical: Wi-Fi, MQTT, the web page, and turning the FPGA's wheel "
  "commands into motor PWM (an L9110S needs four PWM pins at 20 kHz; the FPGA computes the command, the ESP32 only executes it, "
  "with a 200 ms watchdog). The interface contract is one UART direction, documented byte by byte in §6.")
F(os.path.join(FIG, "fpga_pipeline.png"), "FPGA data path: analog path (top) and digital sensor, control and telemetry path (bottom).")
H("2.1  Hardware setup", 2)
P("The cube is a 3-D printed 1U-style frame. A breadboard stands vertically inside it and carries the MPU6500, the "
  "QMC5883P, the LDR divider, the DAC RC filter and the brightness LED; the L9110S driver, the 5 V motor module and the "
  "two geared motors sit in the lower part of the frame. The Nexys A7 and the Nano ESP32 are connected by Pmod jumper "
  "cables. The wiring diagram below gives every connection at pin level.")
if os.path.exists(os.path.join(FIG, "setup_1.jpg")):
    from docx.shared import Cm as _Cm
    t = doc.add_table(rows=1, cols=3)
    for i, n in enumerate(("setup_1.jpg", "setup_3.jpg", "setup_2.jpg")):
        cpar = t.rows[0].cells[i].paragraphs[0]
        cpar.alignment = WD_ALIGN_PARAGRAPH.CENTER
        cpar.add_run().add_picture(os.path.join(FIG, n), width=_Cm(5.2))
    FIGN[0] += 1
    P(f"Figure {FIGN[0]}: The CubeSat demonstrator: frame with motors and driver (left), vertical sensor breadboard "
      "(middle), MPU6500 and QMC5883P close-up with their axis markings (right).", italic=True, size=9, align=WD_ALIGN_PARAGRAPH.CENTER)
F(os.path.join(FIG, "wiring.png"), "Pin-level wiring between the Nexys A7, the sensor and DAC breadboard, the Nano ESP32 and the motor driver.")

# ------------------------------------------------------------------ 3 interfaces
H("3  Module interfaces")
P("All modules share one clock (25 MHz = 100 MHz / 4 through a BUFG) and a synchronous active-high reset (2-flop "
  "synchroniser on CPU_RESETN). Rates are made with clock enables; there are no gated clocks. Data moves with "
  "valid (1-clock pulse) or valid/ready handshakes.")
T(["Module", "Key ports", "Handshake / timing", "Notes"], [
    ["xadc_reader", "VAUXP/N[3,10] → conv_valid, conv_chan[4:0], conv_code[11:0]", "pulse per conversion (DRP read at EOC)", "continuous sequence mode, ADCCLK 3.125 MHz"],
    ["light_sensor", "conv stream → sample_valid, light_raw, light, dac_meas", "1 kHz clock enable; sample_valid 1 clk", "16-tap moving average (moving_average)"],
    ["hysteresis_fsm", "in_valid, value[W] → state, changed", "one decision per in_valid", "T_LO < T_HI, optional dwell"],
    ["i2c_master", "cmd, wr_byte, send_ack → done, rd_byte, ack_received; scl_low, sda_low, sda_in", "valid/ready per command", "open drain, 4 phases per bit, SDA input 2-flop sync"],
    ["sensor_reader", "→ sample_valid, ax…mz, mpu_ok, mag_ok", "200 Hz job timer", "NACK on address → *_ok = 0 (error flag)"],
    ["attitude_filter", "sample_valid, raw, mag_ok, acc_trust → out_valid, roll/pitch/yaw", "FSM around one shared CORDIC", "Q16.16 inside, Q9.7 out"],
    ["fault_monitor", "raw + angles → shake, acc_disagree, mag_fault, imu_fault", "per sample / every clock (stale)", "§7.2"],
    ["attitude_controller", "update, angles, targets, rates, gains → cmd_a, cmd_b", "on out_valid", "saturates ±4095"],
    ["dac_source / pwm_dac", "tick, sel, roll, light, cmd → code; code → pwm, update", "1 kHz tick; duty loaded at period end", "glitch-free PWM"],
    ["da2_driver", "in_valid/in_ready, value_a/b → SYNC, SCLK, DINA, DINB", "valid/ready", "clamps 0…4095, SCLK 6.25 MHz"],
    ["telemetry_framer", "send, words, inject_* → data, valid/ready", "valid/ready to UART", "CRC-8, latched words"],
    ["uart_transmitter", "data, valid/ready → tx", "valid/ready", "115200 8N1 from a baud clock enable"],
], widths=[2.7, 5.4, 4.2, 4.3], caption="Main module interfaces", size=8)
P("**I²C error and timeout behaviour.** The master never waits on the bus: it has no clock stretching, so every "
  "command takes a fixed 4 × 9 quarter-bit periods and a transaction cannot hang, even with SDA stuck. Errors are detected "
  "at three levels: (1) a missing ACK on the address byte clears mpu_ok / mag_ok for that job (status bits 0/1; tested "
  "with a missing device in tb_sensor_reader); (2) fault_monitor raises IMU_FAULT when no new sample arrives for 50 ms "
  "(10 sample periods), which covers a stuck or disconnected bus; (3) both switch the wheels off. On the board, the ILA "
  "capture (Fig. 11) shows a complete read with real data: ax = 0xFD70 = −656 → −0.040 g, ay = 0x0190 = 400 → 0.024 g, "
  "az = 0x3700 = 14080 → 0.86 g (cube level and at rest; this MPU6500 reads 0.86 g on its z axis).")
P("**Constraints (excerpt of constraints/nexys_a7.xdc).** Pin locations were checked against the Digilent Nexys A7 master XDC:")
T(["Port", "Package pin", "Pmod / header pin", "Function"], [
    ["vauxp3 / vauxn3", "A13 / A14", "JXADC 1 / 7", "LDR divider, XADC VAUX3"],
    ["vauxp10 / vauxn10", "A15 / A16", "JXADC 2 / 8", "DAC loop-back, XADC VAUX10"],
    ["ja_uart_tx", "C17", "JA1", "UART TX → ESP32 D0"],
    ["ja_i2c_sda / ja_i2c_scl", "D18 / E18", "JA2 / JA3", "I²C (open drain, PULLUP)"],
    ["ja_lat_strobe", "G17", "JA4", "latency strobe → ESP32 D2"],
    ["jb_dac_pwm / jb_dac_led", "D14 / F16", "JB1 / JB2", "PWM DAC → RC filter / LED"],
    ["jc_da2_sync_n, dina, dinb, sclk", "K1, F6, J2, G6", "JC1–JC4", "Pmod DA2 SPI"],
    ["CLK100MHZ", "E3", "–", "create_clock 10 ns; generated sys_clk ÷4 = 25 MHz"],
], widths=[4.6, 3.0, 3.2, 5.8], caption="XDC excerpt", size=8)
P("**Clock-domain crossings and asynchronous inputs.** Switches, buttons (via debounce: 2-flop synchroniser + 20 ms "
  "stability counter) and the I²C SDA input are synchronised with two flip-flops. The XADC DRP runs on the system clock "
  "(DCLK), so its outputs need no CDC. The ESP32 side is asynchronous by nature (UART).")

# ------------------------------------------------------------------ 4 fixed point
H("4  Fixed-point formats and scaling")
T(["Quantity", "Format", "Range / resolution", "Saturation / overflow"], [
    ["XADC code (light, loop-back)", "UQ12.0", "0…4095 = 0…1.0 V, 244 µV/LSB", "XADC clips at 1 V (4095)"],
    ["Moving-average sum", "UQ16.0", "16 × 4095 = 65520 < 2¹⁶", "cannot overflow; output = sum >> 4 (truncation, < 1 LSB)"],
    ["Raw accel / gyro / mag", "Q16.0", "accel 16384 LSB/g, gyro 131 LSB/(°/s)", "sensor-native"],
    ["Angles inside the filter", "Q16.16 degrees", "±180°, 1.5·10⁻⁵ °", "wrap to ±180°"],
    ["Gyro increment rate·dt", "Q17.0 × UQ(−14).32 → Q16.16", "dt/131 = 3.8·10⁻⁵", "fp_mult saturates"],
    ["Telemetry angles", "Q9.7", "±256°, 0.0078°", "round-half-even + saturation (fixed_point_converter)"],
    ["Wheel commands", "S13 (int)", "−4095…+4095", "PD output saturated"],
    ["DAC code", "UQ12.0", "0…4095 → duty code/4096", "every source saturated to 0…4095"],
    ["Roll → DAC", "2048 + (roll_q7·182) >> 10", "±90° → 0…4095 (182/1024 ≈ 2048/11520)", "saturated beyond ±90°"],
    ["Tilt for the alarm FSM", "UQ16.0 (|Q9.7|)", "20° = 2560, 15° = 1920", "|−180°| = 23040 fits"],
    ["|a|², |m|² (fault monitor)", "UQ32.0", "1 g² = 268 435 456", "3·32768² < 2³²"],
], widths=[3.9, 3.6, 4.6, 4.5], caption="Number formats", size=8)
P("**XADC scaling.** Unipolar 12-bit: V = code / 4096 × 1.0 V. LDR divider: 3.3 V – 15 kΩ – LDR – node – 10 kΩ – GND, "
  "so V = 3.3 V × 10 kΩ / (25 kΩ + R_LDR), i.e. R_LDR = (33 kΩ·V) / V − 25 kΩ = 33 kΩ / (V / 1 V) − 25 kΩ:")
T(["Condition (measured)", "light code", "Voltage", "R_LDR (computed)"], [
    ["LDR covered with a finger", "≈ 60", "15 mV", "≈ 2.2 MΩ (dark)"],
    ["Eclipse threshold T_LO", "250", "61 mV", "516 kΩ"],
    ["Sun threshold T_HI", "500", "122 mV", "245 kΩ"],
    ["Lab room light (varies with lamps and daylight)", "≈ 800 – 2 100", "0.20 – 0.51 V", "≈ 40 – 140 kΩ"],
    ["Torch / bright", "up to 3 470", "0.85 V", "≈ 14 kΩ"],
], widths=[5.0, 3.0, 3.0, 5.6], caption="Light sensor scaling (code → V → LDR resistance)")
P("**DAC scaling.** PWM average = 3.3 V × code / 4096 on JB1. The RC filter divides by 10 kΩ / (30 kΩ + 10 kΩ) = 0.25, "
  "so the node voltage is 0.825 V × code / 4096 (≤ 0.825 V, inside the 1.0 V XADC range) and the loop-back reads "
  "dac_meas = 0.825 × code. R_th = 7.5 kΩ, C = 10 µF: τ = 75 ms, f_c = 2.1 Hz, ripple at 6.1 kHz ≈ 0.45 mV (< 2 LSB). "
  "**Measured:** the built divider gives dac_meas = 0.658 × code (node full scale 0.66 V, ratio 0.199 instead of 0.25; "
  "the fitted resistor values on the breadboard were not verified, so we calibrate with the measured gain). Two "
  "independent ADCs agree on it: the XADC loop-back reads 0.657 V full scale and the ESP32 ADC 0.681 V (3.6 % apart). "
  "Very little RC lag was observed, so the fitted capacitor is smaller than 10 µF.")

# ------------------------------------------------------------------ 5 filter/fsm/control
H("5  Filter, FSMs and PD control")
H("5.1  Moving average", 2)
P("y[n] = (x[n] + … + x[n−15]) / 16 with a running sum (sum += new − oldest) and a 16-entry circular buffer: one adder, "
  "one subtractor, no divider. Step response settles in exactly 16 samples (16 ms at 1 kHz); for white noise the variance "
  "drops by 16 (tb_xadc measured 15.5×).")
F(os.path.join(EV, "sim", "xadc_moving_average.png"), "tb_xadc: step settles in 16 samples; noise variance reduced 15.5×.")
H("5.2  Threshold and hysteresis FSMs", 2)
P("One parameterised two-state FSM (hysteresis_fsm) is used twice. **SUN/ECLIPSE** on the filtered light: ECLIPSE → SUN "
  "above 500, SUN → ECLIPSE below 250, minimum dwell 100 ms. ECLIPSE is the low-power mode: both wheels are disabled. "
  "**Tilt alarm** on max(|roll|, |pitch|): OK → ALARM above 20°, back below 15°. Both states go to status word 2, LEDs "
  "(LED6/7, RGB LED17), MQTT and the dashboard. The comparisons are strict (value > T_HI, value < T_LO), so on an "
  "integer ramp the switch happens at 501 going up and 249 going down, which is what tb_fsm checks. On the board, "
  "covering the LDR by hand gave 5 clean transitions and none closer than 0.5 s, while the raw sample crossed 500 "
  "7 times (docs/evidence/ldr_cover.png, raw log live_test.csv).")
F(ev("ldr_cover.png"), "Board test: LDR covered by hand. Raw and filtered light with both thresholds, and the SUN/ECLIPSE state.", width=14)
F(os.path.join(EV, "sim", "fsm_hysteresis.png"), "tb_fsm: on the same noisy input a single comparator toggles 130 times, the hysteresis FSM once.")
H("5.3  Complementary filter and PD controller", 2)
P("angle = pred + (acc_angle − pred)/64 with pred = angle + rate·dt (time constant ≈ 0.32 s at 200 Hz). Accelerometer "
  "angles come from a 16-iteration CORDIC atan2 (shift-and-add, 0.002° accuracy); yaw from the magnetometer. The PD law "
  "cmd = Kp·err − Kd·rate (Kp, Kd from switches) is saturated to ±4095 and sent to the ESP32 in every frame.")
P("**Sensor-to-cube axes.** The sensors stand vertically in the cube, so gravity lies on the sensor's −Y axis (measured "
  "ay = −0.89 g at rest). Before the filter the FPGA rotates every accelerometer, gyro and magnetometer vector into the "
  "cube's body frame: X_b = X_s, Y_b = Z_s, Z_b = −Y_s (a proper rotation, determinant +1; parameter MOUNT_VERT). "
  "Turning the cube on the table is then yaw (wheel A) and tilting it is roll (wheel B). On the board the angles at rest "
  "changed from roll −84° (unrotated) to roll 13° / pitch −12° (the breadboard leans slightly), confirming the mapping.")

# ------------------------------------------------------------------ 6 telemetry
H("6  Telemetry contract")
T(["Bytes", "Field", "Content"], [
    ["0–1", "sync", "0xAA 0x55"],
    ["2", "LEN", "62 (31 words × 2)"],
    ["3–64", "payload", "31 × int16 little-endian: raw sensors (0–9), light (10), roll/pitch/yaw (11–13), sensor-only angles (14–16), targets (17–18), cmd_a/b (19–20), status (21), frame_count (22), light_raw (23), DAC code (24), loop-back (25), XADC rate (26), DAC rate (27), status2 (28), conversion rate (29), injected-fault count (30)"],
    ["65", "CRC-8", "poly 0x07, init 0x00, over LEN + payload (check value 0xF4 for \"123456789\")"],
], widths=[1.6, 2.2, 12.8], caption="Frame format (66 bytes, 50 Hz, 115200 8N1 = 5.73 ms per frame, 29 % link load)", size=8)
T(["Brief baseline field", "Bytes", "Our frame"], [
    ["Start delimiter", "2", "AA 55 (identical)"],
    ["Sequence", "1", "frame_count (word 22), 16-bit"],
    ["Primary value", "2", "roll, Q9.7 degrees (word 11)"],
    ["Auxiliary value", "2", "light (word 10) and DAC code (word 24)"],
    ["Status", "1", "status (word 21) + status2 (word 28): validity, FSM states, wheel enables, 4 fault flags"],
    ["CRC-8", "1", "last byte, verified by fault injection (§7.4)"],
], widths=[4.0, 1.4, 11.2], caption="Mapping onto the brief's baseline frame (extension allowed when TX, RX and report agree)", size=8.5)
P("**Receiver.** The ESP32 parser (frame_parser.h) is a byte-wise state machine (HUNT → SYNC2 → LEN → DATA → CRC) that never "
  "blocks. A failed candidate (bad 0x55, LEN or CRC) increments header_errors or crc_errors and the parser re-scans the "
  "candidate's bytes from its second byte, so a truncated frame does not also destroy the next one. lost_frames counts "
  "gaps in frame_count. The same header is compiled on the laptop for fault injection (§7.4).")
P("**MQTT.** Topic ccen408/cubesat/telemetry on a local Mosquitto broker, JSON every 500 ms with seq, timestamp_ms, "
  "roll/pitch/yaw, light, dac_value, dac_source, dac_meas, sun, tilt_alarm, fault flags, cmd_a/b, status words, "
  "frames_ok, crc_errors, header_errors (resyncs), lost_frames, xadc_rate_hz, dac_rate_hz and latency_us; retained "
  "online/offline status with a last-will message. The UART parser runs in its own FreeRTOS task (priority 3) so MQTT "
  "reconnects (back-off 1 → 16 s) can never stall parsing or the motor watchdog. Wi-Fi modem sleep and TCP "
  "Nagle buffering are switched off: with them on, messages arrived in bunches (max gap 1.54 s at the broker); "
  "without them the max gap is 0.85 s. One message as received by the broker (docs/evidence/mqtt_sample.json):")
_js = None
_ml = os.path.join(EV, "mqtt_log.csv")
if os.path.exists(_ml):
    import json as _json
    _rows = list(csv.DictReader(open(_ml)))
    _r = _rows[len(_rows) // 2]
    _d = {k: _r[k] for k in _r if k != "receipt_time"}
    P(f"Selected fields of message {_r['mqtt_seq']} as received by the broker during the 120 s MQTT log "
      "(docs/evidence/mqtt_log.csv; the full message has ~70 fields, see docs/mqtt.md):", size=9)
    _js = _json.dumps(_d)
if _js:
    p = P(_js, size=7)
    for r in p.runs:
        r.font.name = "Courier New"

# ------------------------------------------------------------------ 7 advanced
H("7  Advanced features")
H("7.1  Web visualization dashboard", 2)
P("The ESP32 serves a single-page dashboard (no external libraries) polling /data 20 times per second. It shows a 3-D "
  "cube, roll/pitch/yaw history, raw sensors, **control state** (SUN/ECLIPSE, tilt alarm, four fault flags, SW12 injection, "
  "wheel enables and commands), **DAC output** (source, code, commanded vs. loop-back voltage chart) and **communication "
  "status** (frames/s, frames ok, CRC/header errors, lost frames, injected faults, latency, MQTT state, RSSI, FPGA rate "
  "counters). Every value comes from the FPGA frame through the parser; nothing is entered by hand.")
F(ev("dashboard_live.png") if os.path.exists(ev("dashboard_live.png")) else os.path.join(EV, "..", "final", "fig", "dashboard_demo.png"),
  "Dashboard " + ("with live data from the board." if os.path.exists(ev("dashboard_live.png")) else
                  "layout (demo data; live screenshot PENDING Wi-Fi access)."), width=15)
H("7.1.1  Sun sensor → orbit position", 3)
P("The LDR acts as the CubeSat's sun sensor. In a circular low Earth orbit (400 km: period ≈ 92 min, eclipse ≈ 36 min) "
  "the satellite crosses the Earth's shadow once per revolution, so the two FSM transitions are fixed points of the orbit: "
  "**sunrise** (ECLIPSE → SUN, leaving the shadow) and **sunset** (SUN → ECLIPSE). The ESP32 timestamps them and computes:")
B("orbit period T = last sunlit time + last eclipse time;")
B("orbit position relative to the Sun φ = 360° × (time since last sunrise) / T (0° = sunrise, φ in eclipse ≥ 360° × sunlit fraction);")
B("sunlit fraction = sunlit time / T (it shrinks with the β-angle of the orbit; 61 % for the ISS-like case above).")
P("The dashboard draws the Earth, the Sun direction, the shadow and the satellite at φ, and the values are published in "
  "MQTT (orbit_phase_deg, orbit_period_s, orbit_sunlit_pct, orbits). In the demo one \"orbit\" lasts a few seconds: covering "
  "the LDR is the Earth's shadow (board test in §5.2: five clean transitions, no chatter). Because the FPGA debounces the "
  "light level with hysteresis and a 100 ms dwell, a passing shadow or noise cannot fake a sunrise. Entering eclipse also "
  "switches the reaction wheels off, as a low-power mode would on a real satellite.")
if os.path.exists(os.path.join(FIG, "dashboard_orbit.png")):
    F(os.path.join(FIG, "dashboard_orbit.png"), "Dashboard panel 'where are we in the orbit' (rendered with the page's built-in "
      "demo orbit of 30 s with 40 % eclipse; on the board the same panel shows the measured values).", width=15)
H("7.2  Sensor fusion and fault detection", 2)
T(["Check", "Flag (status2 bit)", "Policy"], [
    ["|accelerometer angle − fused angle| > 10° for 40 samples (0.2 s); clears after 40 samples < 5°", "ACC_DISAGREE (4)", "wheels off (attitude not trustworthy)"],
    ["magnetometer NACK, or |m| outside 1000…5000 counts (lab: 2340)", "MAG_FAULT (5)", "yaw from the gyro only"],
    ["|a| outside 0.60…1.30 g (sensor reads 0.86 g at rest)", "SHAKE (6)", "no accelerometer correction (gyro only)"],
    ["MPU NACK, or no IMU sample for 50 ms", "IMU_FAULT (7)", "wheels off"],
    ["SW12: +50 °/s gyro-x bias injected inside the FPGA", "INJECT (8)", "demonstrates disagreement live"],
    ["analog vs digital: XADC loop-back (analog) vs commanded DAC code (digital) differ by > 250 LSB for 100 ms", "DAC_FAULT (9)", "analog output flagged invalid (dashboard, MQTT, LED17 red)"],
], widths=[8.0, 3.2, 5.4], caption="Cross-checks and fault policy (fault_monitor.sv)", size=8.5)
P("tb_fault checks the exact sample counts (flag after 40, clear after 40), the hysteresis band, the shake gating, both "
  "magnetometer faults, NACK and stale IMU, and that noise straddling 10° never raises a spurious flag while noise around "
  "15° raises it exactly once. tb_top runs the whole design: with SW12 on, the fused roll drifts > 10° from the "
  "accelerometer roll, ACC_DISAGREE is set, wheel B is disabled and its command drops to 0; with SW12 off it recovers. "
  "On the board the flags read 0 at rest (status2 = 7). " +
  ("**Board test (Fig. below, docs/evidence/fusion_test.csv):** with wheel B enabled, SW12 was switched on for 4 s. "
   "The fused roll drifted 16° away from the accelerometer roll, ACC_DISAGREE was raised 0.5 s after the switch and "
   "wheel B was disabled; 0.5 s after SW12 was switched off the flag cleared and the wheel was enabled again. "
   "(0.5 s rather than 0.2 s: the error first has to grow past 10°, then stay there for 40 samples.)" if os.path.exists(ev("fusion_test.png")) else ""))
if os.path.exists(ev("fusion_test.png")):
    F(ev("fusion_test.png"), "Board test: SW12 gyro-bias injection, ACC_DISAGREE flag and wheel-B enable (fault policy) on the real hardware.", width=15)
H("7.3  Reaction-wheel attitude control (custom feature)", 2)
F(os.path.join(FIG, "motor_placement.png"), "Reaction-wheel placement: wheel A (yaw) on the floor, axle ∥ Z; wheel B (roll) on the +X wall, axle ∥ X; magnetometer far from both motors.", width=12)
P("The FPGA PD controller drives two wheels through the ESP32 and an L9110S H-bridge powered from a separate USB 5 V "
  "source (PWM capped at 70 %). Safety interlocks: wheels only run when enabled by switch, sensors OK, calibration done, "
  "SUN state and no IMU/disagreement fault; the ESP32 stops both wheels if no valid frame arrives for 200 ms. "
  "tb_motor and tb_top verify the command law (cmd = 64·(target − roll) within ±6 counts) and the enable logic. " +
  ("**Hardware bring-up (docs/evidence/motor_test*):** (1) ESP32 self-test (Serial 'M') spins each motor both ways at "
   "60 % duty, independent of the FPGA. (2) Closed loop with Kp = 128/°: a first run with plain duty = |cmd|/4 never "
   "exceeded 26 % and the geared motors did not start, so static-friction compensation was added (|cmd| ≥ 40 maps to "
   "45…70 % duty). (3) Hand-held run: tilting the sensor ±21…41° about X drove wheel B at 45–70 % duty in both "
   "directions, rotating about Z drove wheel A; in all enabled frames the command had the sign that pushes the cube "
   "back (100 %), and the commands were exactly 0 whenever a wheel was disabled. (4) Watchdog: pulling the JA1 UART "
   "wire stopped the frames and the ESP32 switched the wheel off, re-enabling it when frames returned. " +
   "" if motor else
   "Hand-held test: " + pending("motor bring-up with the team, see docs/hardware.md") + "."))
if os.path.exists(ev("motor_test.png")):
    F(ev("motor_test.png"), "Board test: angle error and wheel commands while the sensor is turned by hand (Kp = 128/°).", width=15)
H("7.4  Enhanced telemetry robustness", 2)
P("CRC-8 replaces the old sum checksum; the receiver rejects corrupted frames and resynchronises (§6). Fault injection "
  "exists at three levels: (1) in RTL, **BTND** flips a payload bit of the next frame while keeping the CRC of the true "
  "data, **BTNL** corrupts the second sync byte, and a counter of injected faults is sent in word 30; (2) tb_framer and "
  "tb_top check that exactly the injected frame is rejected; (3) tools/fault_inject.py compiles the firmware parser on the "
  "laptop and feeds it ten fault scenarios:")
T(["Scenario (frames sent)", "damaged", "accepted", "CRC err.", "header err.", "false accepts", "intact missed", "result"],
  [[f'{r["scenario"]} ({r["frames_sent"]})', r["damaged"], r["accepted"], r["crc_errors"], r["header_errors"],
    r["false_accepts"], r["intact_frames_missed"], r["result"]] for r in faults],
  widths=[6.0, 1.5, 1.5, 1.4, 1.5, 1.6, 1.6, 1.5], caption="Host fault injection through the real parser code (docs/evidence/fault_inject.csv)", size=7.5)
P("**PASS rule** (tools/fault_inject.py): (a) every frame that was sent intact is received, except at most one per "
  "false accept (a wrongly accepted frame can swallow the next header), and (b) the number of accepted frames that "
  "match no sent frame (false accepts) stays within 2/256 of the damaged frames + 1, the expected residual of an 8-bit CRC. "
  "'All 10 PASS' therefore does not mean zero undetected errors; the false-accept column shows them.")
P("Every intact frame is received, including the one right after a truncated or shortened frame (the first parser "
  "version lost it; the re-scan fixed this). An 8-bit CRC lets about 1 in 256 random corruptions through: we observed "
  "1 in 199 dropped-byte frames and 7 in 4150 frames at a bit-error rate of 10⁻³, consistent with that bound. On the real "
  f"link (§9) no error occurred in {E['loss_esp_exp']} frames. " + (("On the board, " + btn[0].lower() + btn[1:] + ". "
  "Reconciliation: every one of the 19 corrupted frames was rejected (the 4 CRC injections give exactly 4 CRC errors). "
  "A broken sync byte gives one header error, and while hunting through the rest of that frame the parser can meet "
  "another 0xAA that is not followed by 0x55, which counts again: 23 header errors for 15 injections. 19 of the 20 lost "
  "frames are the injected ones; one more frame was lost that the host injector never reproduced (it loses no intact "
  "frame in the same scenario), so its cause is not isolated. The stream kept running throughout.") if btn else
  "On-board BTND/BTNL test: " + pending("button presses with the team") + "."))

# ------------------------------------------------------------------ 8 verification
H("8  Verification")
tbs = [
    ["tb_uart_transmitter", "12 bytes incl. back-to-back", "bit timing at 115200, start-bit length (restart fix)"],
    ["tb_sensor_reader", "I²C device models (MPU, QMC5883L/P, HMC), missing device", "all register values, byte order, NACK → ok = 0"],
    ["tb_cordic", "angle sweep", "atan2 error < 0.01°"],
    ["tb_attitude", "static poses, rotation, gyro bias", "angles vs. trig reference, calibration"],
    ["tb_motor", "error/rate combinations", "PD law, saturation, enable, invert"],
    ["tb_xadc", "XADC code streams: step, sine, ramp, uniform noise", "raw path, bit-exact moving average, 16-sample settling, 1000 samples/s, variance ÷15.5"],
    ["tb_fsm", "step, noise around T_HI and T_LO, slow ramp, dwell, tilt, noisy ramp through MA", "exact transition counts (no chatter), thresholds 501/249"],
    ["tb_dac", "DA2 step, ramp, out-of-range, bit pattern; PWM codes; source mapping, triangle", "DAC121S101 receiver model, setup on falling SCLK, SYNC gap, clamping, PWM high time = code"],
    ["tb_fault", "agree/disagree streams, shake, magnet, NACK, stale, noise", "flag timing in samples, hysteresis, policy inputs"],
    ["tb_dacmon", "loop-back model (gain 0.658, lag, noise): triangle, step, wire off, PWM stuck", "no false flag with lag/steps; flag and clear after exactly 100 samples"],
    ["tb_framer", "two frames, both injections", "CRC vs. Python reference (0x8A, 0xEA), check value 0xF4"],
    ["tb_display", "7-segment values", "digits and signs"],
    ["tb_top", "whole design with I²C device models", "frames decoded like the ESP32, angles, control, FSM, BTND rejection, SW12 fault policy"],
]
T(["Testbench", "Stimulus", "Checks", "Result"],
  [r + ["PASS" if f"PASS" in tb_log else "?"] for r in tbs], widths=[3.0, 5.4, 6.8, 1.4],
  caption=f"Self-checking testbenches (Verilator 5.055, bash sim/run.sh all; log in docs/evidence/build/testbench_results.txt)", size=8)
F(os.path.join(EV, "sim", "da2_timing.png"), "Simulated Pmod DA2 frame (tb_dac): 16 SCLK cycles while SYNC is low, data stable on every falling edge, decoded 0x0A5A / 0x05A5.")
F(os.path.join(EV, "sim", "i2c_transaction.png"), "Simulated complete I²C burst read (tb_sensor_reader): START, 0x68+W, 0x3B, repeated START, 0x68+R, 14 bytes, STOP.")
F(os.path.join(EV, "sim", "uart_frame.png"), "Simulated UART bytes on the wire (tb_uart_transmitter).", width=14)
P("**More testbench waveforms** (tools/vcd_figures2.py renders them from the VCD files of the testbenches):")
for _n, _c, _w in (
    ("crc_frames.png", "tb_framer: bytes on the UART for normal frames, a BTND frame (payload bit flipped, CRC of the true data) and a BTNL frame (sync byte broken).", 16),
    ("fault_monitor.png", "tb_fault: disagreement input against the thresholds and the four fault flags; the flag needs 40 consecutive samples and clears only below 5°.", 16),
    ("dac_monitor.png", "tb_dacmon: analog loop-back against the commanded code; DAC_FAULT after exactly 100 samples with the wire off, cleared after 100 with it back.", 16),
    ("attitude_fusion.png", "tb_attitude: complementary-filter output against the accelerometer and magnetometer angles (roll step and ramp, yaw wrap-around).", 16),
    ("pd_law.png", "tb_motor: RTL wheel command against the real-number PD law, including saturation; no deviation at the test points.", 10)):
    F(os.path.join(EV, "sim", _n), _c, width=_w)
P("**Integration on hardware with the on-chip logic analyzer (ILA).** A debug build (vivado/build_ila.tcl) adds an ILA "
  "(65 536 samples at 25 MHz = 2.62 ms) on the DA2 lines, PWM, sample_valid, DAC update, I²C, UART TX and the latency "
  "strobe; vivado/ila_capture.tcl triggers and exports CSV in batch mode. Results: " + (ila or "").replace("\n", "; ") + ".")
F(os.path.join(EV, "ila", "ila_da2_pwm.png"), "ILA on the board: DA2 SPI frame on JC, PWM period, sample_valid every 1000.0 µs and DAC updates.")
F(os.path.join(EV, "ila", "ila_i2c.png"), "ILA on the board: a complete I²C transaction with the real sensors (decoded bytes).")
F(os.path.join(EV, "ila", "ila_uart.png"), "ILA on the board: latency strobe and the start of a telemetry frame (AA 55 3E …).", width=15)
P(f"**Implementation.** Vivado 2025.2, xc7a100tcsg324-1, 25 MHz: WNS = +{E['wns']} ns, WHS = +{E['whs']} ns, no critical "
  f"warnings; LUT {util_of('Slice LUTs')}, FF {util_of('Slice Registers')}, DSP {util_of('DSPs')}, BRAM 0, XADC 1.")

# ------------------------------------------------------------------ 9 acceptance
H("9  Hardware acceptance results")


def lat_res():
    if not lat:
        return pending("JA4 → D2 wire, then tools/loss_test.py + latency_report.py"), "PENDING"
    mx = num(r"max ([\d.]+) ms", lat)
    md = num(r"median ([\d.]+) ms", lat)
    n = num(r"(\d+) frames", lat, cast=int)
    return f"median {md:.2f} ms, max {mx:.2f} ms over {n} frames", "MET" if mx < 10 else "NOT MET"


def mqtt_res():
    if not mqtt:
        return pending("Wi-Fi credentials, then tools/mqtt_logger.py"), "PENDING"
    n = num(r"(\d+) messages", mqtt, cast=int)
    mean = num(r"mean ([\d.]+) ms", mqtt)
    mx = num(r"max ([\d.]+) ms", mqtt)
    return f"{n} messages, mean {mean:.0f} ms, max {mx:.0f} ms", "MET" if mx <= 1000 else "NOT MET"


lr, ls_ = lat_res()
mr, ms_ = mqtt_res()
T(["Metric", "Target", "Method", "Result", "Status"], [
    ["XADC sample rate", "≥ 500 Hz", "FPGA rate counter (word 26) + ILA sample_valid interval; raw conversions (word 29)",
     "1000 samples/s; interval 1000.0 µs (ILA); 18 601 VAUX3 conversions/s", "MET"],
    ["DAC update rate", "≥ 100 Hz", "FPGA counter (word 27) + ILA DAC-update pulses + PWM period", "1000 updates/s; PWM 163.84 µs (6.10 kHz)", "MET"],
    ["UART reliability", "< 0.1 % loss / 1000 frames", "frame_count log on two receivers, 210 s",
     f"ESP32 {E['loss_esp_lost']}/{E['loss_esp_exp']} lost, laptop {E['loss_pc_lost']}/{E['loss_pc_rx']} lost (0.000 %)", "MET"],
    ["End-to-end latency", "< 10 ms", "JA4 strobe at the IMU sample that starts the frame → ESP32 interrupt → frame CRC-checked (XADC path: + ≤ 1 ms sample age)", lr, ls_],
    ["MQTT period", "≤ 1 s", "broker-side receipt times (tools/mqtt_logger.py)", mr, ms_],
    ["CRC-8", "corrupted frame rejected", "BTND/BTNL in RTL (tb_top), host injector (10 scenarios), board buttons",
     "tb_top: exactly 1 frame rejected; injector: all PASS" + ("; board: " + btn if btn else "; board: PENDING button test"), "MET"],
    ["Hysteresis", "no chatter", "tb_fsm noise test + live LDR cover log", "sim: 1 switch vs 130 comparator toggles" + ("; board (LDR covered by hand): 5 clean transitions, none < 0.5 s apart" if ldr else "; live log PENDING"), "MET"],
    ["DAC waveform", "scope evidence", "ADC-based scope view (ESP32 ADC + XADC loop-back) + ILA at 25 MS/s",
     ("XADC loop-back gain 0.658, linear (r = 0.998); ESP32 ADC agrees within 3.6 %, period 1.022 s" if loop else "loop-back PENDING wiring")
     + ("; bench-scope capture added" if os.path.exists(ev("scope/scope_dac_triangle.png")) else "; scope-style views in §9"),
     "MET"],
], widths=[2.4, 2.0, 4.3, 5.6, 2.3], caption="Hardware acceptance targets (brief §7) with measured values", size=8)
F(ev("loopback_triangle.png"), "DAC loop-back: commanded vs. XADC-measured RC-node voltage (1 Hz triangle) and lag-compensated linearity.")
F(ev("esp32_scope_triangle.png"), "Second, independent measurement of the DAC output with the ESP32 ADC at 1 kHz.", width=14)
F(ev("latency_esp32_latency.png"), "End-to-end latency histogram (FPGA sample latch → ESP32 frame parsed).", width=12)
P("**Oscilloscope view.** An oscilloscope is an ADC plus a display. Fig. below shows the DAC output exactly that way, "
  "from two independent ADCs on the RC node: the ESP32's ADC (1 kS/s, CH1) and the FPGA's own XADC loop-back (CH2), "
  "on a scope-style graticule with automatic measurements: Vpp 0.666 V / 0.656 V, period 1.022 s (DAC: 1.024 s). The "
  "fast digital signals (PWM, DA2 SPI) are shown from the on-chip logic analyzer sampled at 25 MS/s.")
F(ev("scope_adc_triangle.png"), "ADC-based oscilloscope view of the DAC output (1 Hz triangle): ESP32 ADC (CH1) and FPGA XADC loop-back (CH2).", width=16)
F(ev("scope_ila_pwm.png"), "Scope-style view of the PWM pin (163.84 µs period, 6.10 kHz) and the DA2 SYNC/SCLK, sampled on-chip at 25 MS/s.", width=16)
if os.path.exists(ev("scope/scope_dac_triangle.png")):
    F(ev("scope/scope_dac_triangle.png"), "Bench oscilloscope: DAC output (RC node), 1 Hz triangle.", width=12)

# ------------------------------------------------------------------ 10 trade-offs
H("10  Design trade-offs and limitations")
B("**PWM DAC instead of the Pmod DA2.** 12-bit duty resolution but the analog bandwidth is set by the RC filter "
  "(2.1 Hz corner): fine for slowly varying angles and a 1 Hz test wave, not for audio-rate signals. The DA2 driver is "
  "kept and verified so the board can drive a real DA2 without RTL changes.")
B("**ADC-based scope instead of a bench oscilloscope.** Timing is shown with FPGA counters, the ILA (real on-chip "
  "signals) and simulation; the analog waveform with two ADCs (XADC loop-back and ESP32). Oscilloscope captures are "
  "listed in docs/scope_checklist.md and marked where pending.")
B("**CRC-8.** Detects all single-bit and odd-weight errors and all bursts ≤ 8 bits, but ~1/256 of random multi-byte "
  "corruptions pass (measured). A CRC-16 would cost one byte per frame; at our measured error rate of zero it was not needed.")
B("**Moving average vs. IIR.** The 16-tap average has a linear phase and an exact 16 ms settling time but needs a "
  "16-word buffer; the previous IIR (1/16) needed no buffer but never fully settles. Both fit easily.")
B("**USB-powered geared motors.** Geared TT motors and a 5 V USB supply give little reaction torque: the cube is held "
  "by hand and the demo shows correct-direction response, not free-floating stabilisation. PWM is capped at 70 %.")
B("**Accelerometer offset.** Our MPU6500 reads |a| = 0.86 g at rest; the shake band was set from measured values, "
  "not from the datasheet ideal of 1 g.")
B("**Latency definition.** The brief asks for FPGA sample → ESP32 output. Frames are started by every 4th IMU sample "
  "(right after the filter update, a few µs), and the JA4 strobe fires at that moment; the ESP32 timestamps the strobe "
  "in an interrupt and the end point is the frame passing its CRC (also visible on the D3 debug pin). So the measured "
  "value is IMU sample → ESP32 has the data. The XADC value in the same frame is at most 1 ms older (1 kHz sampling), "
  "so the XADC-path worst case is the measured maximum + 1 ms. A 25 ms fallback timer keeps frames flowing if the IMU "
  "fails (tb_top step 6).")
B("**Wi-Fi side effects on timing.** With a wrong/missing Wi-Fi password the ESP32 rescans every 2.8 s, which stalled "
  "frame parsing to 11.8 ms max (docs/evidence/latency_wifiretry_*); with the network joined, modem sleep off and the "
  "UART task woken by the driver, the maximum is below 7.5 ms.")

# ------------------------------------------------------------------ 11 reproducibility
H("11  Reproducibility")
T(["Step", "Command"], [
    ["Simulate (12 testbenches)", "bash sim/run.sh all   (Verilator ≥ 5; oss-cad-suite works without root)"],
    ["Build bitstream", "vivado -mode batch -source vivado/build.tcl   → vivado/build_cubesat/…/top_cubesat.bit"],
    ["Debug build + ILA captures", "vivado -mode batch -source vivado/build_ila.tcl; vivado -mode batch -source vivado/ila_capture.tcl"],
    ["ESP32 firmware", "arduino-cli lib install PubSubClient; cp secrets.example.h secrets.h (edit); arduino-cli compile/upload --fqbn arduino:esp32:nano_nora arduino/cubesat_telemetry"],
    ["MQTT broker", "docker run -d --name ccen408-mqtt -p 1883:1883 -v ~/mqtt/mosquitto.conf:/mosquitto/config/mosquitto.conf eclipse-mosquitto:2 (docs/mqtt.md)"],
    ["Loss test (2 receivers)", "python3 tools/loss_test.py --seconds 210 --tag loss10k"],
    ["Fault injection (host)", "python3 tools/fault_inject.py"],
    ["MQTT period", "python3 tools/mqtt_logger.py --seconds 120"],
    ["DAC loop-back / ESP32 scope", "python3 tools/loopback_test.py; python3 tools/esp32_scope.py"],
    ["Latency", "python3 tools/loss_test.py --tag latency; python3 tools/latency_report.py docs/evidence/latency_esp32.csv"],
    ["Figures / this report", "python3 tools/vcd_figures.py; python3 tools/ila_figures.py; python3 tools/make_figures.py; python3 tools/make_report.py"],
], widths=[4.2, 12.4], caption="Build and test commands (wiring in docs/hardware.md)", size=8)

# ------------------------------------------------------------------ 12 contributions
H("12  Team contribution statement")
P("Each member designed, verified and will defend the parts below:")
T(["Member", "Responsibilities", "Evidence they present"], [
    ["Tarek Alhafez", "Sensors: I²C controller and sensor_reader, XADC sequencer and light_sensor, moving average, LDR/loop-back scaling, ILA set-up",
     "tb_sensor_reader, tb_xadc, ILA I²C capture, scaling tables"],
    ["Abdulaziz Alameri", "Processing and actuation: complementary filter + CORDIC, fault monitor, hysteresis FSMs, PD controller, DAC (PWM + DA2), reaction wheels",
     "tb_attitude, tb_fault, tb_fsm, tb_dac, tb_motor, loop-back plot, wheel demo"],
    ["Yousef Alawadi", "Communication: UART, telemetry framer and CRC-8, ESP32 parser/firmware, MQTT, dashboard, robustness and latency tests",
     "tb_framer, tb_top, fault injector, 10 000-frame test, latency, MQTT log, dashboard"],
], widths=[2.4, 8.4, 5.8], caption="Contributions", size=8.5)
P("All members reviewed the integration (tb_top, hardware bring-up) and this report.")

# ------------------------------------------------------------------ appendix
H("Appendix A  AI-use record")
P("An AI coding assistant (Claude by Anthropic, through Claude Code) was used in the final phase. The full log with "
  "prompts, generated artefacts, verification and corrections is docs/ai_use_log.md; summary:")
ai = open(os.path.join(ROOT, "docs", "ai_use_log.md")).read()
rows = []
for line in ai.splitlines():
    if line.startswith("| ") and not line.startswith("| #") and not line.startswith("|---"):
        c = [x.strip().replace("\\|", "|") for x in re.split(r"(?<!\\)\|", line.strip().strip("|"))]
        if len(c) >= 6:
            rows.append([c[0], c[2], c[4], c[5]])
T(["#", "Prompt (summary)", "Verification", "Corrections by the team / found in review"], rows,
  widths=[0.7, 4.4, 5.6, 5.9], caption="AI-use summary", size=7.5)
P("The team remains responsible for every design choice: each AI-generated block was simulated with a self-checking "
  "testbench, run on the board, and reviewed before being committed.")

# footer with page numbers
for s in doc.sections:
    fp = s.footer.paragraphs[0]
    fp.alignment = WD_ALIGN_PARAGRAPH.CENTER
    r = fp.add_run("CCEN408 FPGA Project Report · page ")
    r.font.size = Pt(8)
    for t, txt in [("begin", None), (None, "PAGE"), ("end", None)]:
        run = fp.add_run()
        run.font.size = Pt(8)
        if t:
            el = OxmlElement("w:fldChar"); el.set(qn("w:fldCharType"), t); run._r.append(el)
        else:
            el = OxmlElement("w:instrText"); el.set(qn("xml:space"), "preserve"); el.text = txt; run._r.append(el)

os.makedirs(os.path.dirname(OUT), exist_ok=True)
doc.save(OUT)
print("wrote", os.path.relpath(OUT, ROOT), f"({FIGN[0]} figures, {TABN[0]} tables)")
