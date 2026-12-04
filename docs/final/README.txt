CubeSat Attitude Platform
CCEN408 Digital System Design | Fall 2026 FPGA Course Project
Project identifier: CCEN408, Group 1, Topic B equivalent — Real-Time Attitude Visualization and Telemetry
Target hardware: Digilent Nexys A7-100T and Arduino Nano ESP32

Team and individual contributions
---------------------------------
Tarek Alhafez       Student ID: 100064737
  Project concept, calculations, finite-state machines, attitude estimation,
  wheel controller, DAC, telemetry processing, ESP32 firmware, dashboard,
  system integration and remaining project work.
Abdulaziz Alameri   Student ID: 100064849
  FPGA-to-ESP32 UART link and the I²C interface from the sensors to the FPGA.
Yousef Alawadi      Student ID: 100064895
  CubeSat 3D body design, motor wiring and the LDR light-sensing subsystem.

Submission files
----------------
CCEN408_Presentation.pptx      13 slides with timed notes for all three speakers
CCEN408_Report.pdf             10-page illustrated summary report, including results and limitations
CCEN408_Source.zip             Buildable project, supporting tools and evidence
README.txt                     Team, file list, build and operation instructions

Team recordings to add alongside these files
-------------------------------------------
CCEN408_Demonstration.mp4      Hardware demonstration
CCEN408_Presentation.mp4       Team slide presentation (extended duration approved)

Inside CCEN408_Source.zip
-------------------------
Extract the archive into a short local path without spaces and open Source/.
Attitude, Control, DAC, Display, Filter, I2C, Motor, Telemetry, UART Controller,
XADC, fixed point, top     SystemVerilog modules and the integrated FPGA top
bitstream/top_cubesat.bit Ready-to-program image for the Nexys A7-100T
constraints, vivado       Board XDC, project creation and ILA capture scripts
sim, diag                 15 self-checking benches, sensor model and I²C diagnostic
arduino                   Final Nano ESP32 sketch and initial UART bring-up sketch
tools                     Host parser, fault injector, logging and measurement tools
docs/wiring.png           Board connections, external DAC filter and motor driver
docs/telemetry_frame.md   Byte layout, parser recovery and status flags
docs/mqtt.md              Broker setup, subscription and telemetry fields
docs/evidence             Recorded checks, receiver logs, waveforms and build reports
docs/ai_use_log.md        AI-use record, verification and corrections

Build and run
-------------
1. From Source/, simulate on Linux or WSL with Bash, GNU Make, a C++ compiler
   and Verilator 5.055 (or compatible):
       bash sim/run.sh all
   The runner exits nonzero on a failed or missing verdict. Expect 15 PASS lines.
   bash sim/run.sh top    # Accelerated integration, 83 valid frames
   bash sim/run.sh ship   # Board clock and rates, 360 valid frames 10.000 ms apart
   The ship bench shortens startup and gyro calibration. Across 357 normal
   post-calibration latches the maximum age of the IMU sample was 2.32 us.

2. For immediate use, program bitstream/top_cubesat.bit in Vivado Hardware
   Manager. To rebuild it from source, open a Vivado 2025.2 shell in Source/ and build:
       vivado -mode batch -source vivado/build.tcl
   In Hardware Manager, open the connected Nexys target and program it with:
       vivado/build_cubesat/cubesat.runs/impl_1/top_cubesat.bit

3. Wire the unpowered boards using docs/wiring.png. Connect grounds. Nexys
   JA1 feeds Nano D0 (UART RX); JA2/JA3 are SDA/SCL; JA4 feeds Nano D2 (timing).
   VAUX3 reads the LDR divider and VAUX10 reads the filtered DAC output.
   Use the L9110S driver with a separate 5 V motor supply. Leave motor power
   disconnected during calibration and initial telemetry checks.

4. Set up Mosquitto using docs/mqtt.md. Install the Arduino ESP32 Boards
   package (Arduino Nano ESP32) and the PubSubClient library. In
   arduino/cubesat_telemetry/, copy secrets.example.h to secrets.h and enter
   local Wi-Fi credentials and the broker's LAN address. Open
   cubesat_telemetry.ino, select Arduino Nano ESP32 and the connected USB
   port, then upload. The command-line equivalent, run from Source/, is:
       arduino-cli lib install PubSubClient
       arduino-cli compile --fqbn arduino:esp32:nano_nora arduino/cubesat_telemetry
       arduino-cli upload -p <Nano-USB-port> --fqbn arduino:esp32:nano_nora arduino/cubesat_telemetry
   The FPGA UART runs at 460800 baud. The Nano USB Serial Monitor uses 115200.

5. Lay the cube flat, press BTNU and hold it still through calibration.
   Open the Nano IP printed in the Serial Monitor. For local dashboard access,
   join CubeSat-FPGA (password cubesat123) and visit http://192.168.4.1/.
   MQTT uses the configured LAN broker. With the Docker setup in docs/mqtt.md:
       docker exec ccen408-mqtt mosquitto_sub -t ccen408/cubesat/telemetry -v
   Confirm live frame counts and sensor values. Cover the LDR and check for
   ECLIPSE, then uncover it. Select a DAC source with BTNR and check readback.

6. For the wheel test, enable SW0 (pitch) and SW1 (roll), set SW4 up and
   SW5–SW12 down, and uncover the LDR. Connect motor power after calibration.
   Tilt forward/back for pitch and sideways for roll. Watch the commands and
   wheels respond. SW12 injects a sensor disagreement. A disconnected UART
   stops the motors after 200 ms. Disconnect motor power at the end.

Finding the evidence in Source/docs/evidence/
--------------------------------------------
XADC, I²C and DA2 timing       ila/ila_measurements.txt and the underlying ILA CSVs
LDR input range                live_test.csv, light_raw column (6,000 frames)
Analog calibration             loopback_triangle_summary.txt and esp32_burst_summary.txt
Oscilloscope waveforms         scope/ (DAC carrier, triangle, LDR and motor drive)
Dashboard and fault policy     dashboard_states.png and fusion_test_summary.txt
UART loss and frame latency    loss10k_summary.txt and latency_esp32_latency_summary.txt
Injected link errors           button_injection_earlier_summary.txt (19 injected);
                               button_injection_summary.txt (2 injected in a later run)
MQTT, 15 minutes               mqtt_log_15min.csv and mqtt_log_15min_summary.txt
Wheel direction and eclipse    motor_test_summary.txt and ldr_cover_summary.txt
RTL and timing closure         build/testbench_results.txt and build/timing_summary.rpt
USB serial output latency      usb_latency/ (raw CSV and summary JSON); reproduce with
                               Source/diag/usb_latency/README.txt
The 210-second loss run supplies the baseline loss and parser-latency results. The
40-second latency_summary.txt and before_* files describe earlier settings.

Rebuild the report from Source/ with Tectonic:
    tectonic docs/final/report/main.tex
The command writes docs/final/report/main.pdf. The 12-page reference edition adds
bench wiring checks and a decoded UART frame. Build it with:
    tectonic docs/final/report/full_report.tex
Both editions use report_body.tex and the packaged figures. Physical captures are from the
recorded bench sessions. The later ESP32 wiring-test watchdog change was
compiled and checked on a host with simulated UART loss.
