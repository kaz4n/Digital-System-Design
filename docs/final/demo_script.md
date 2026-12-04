# Live demo script (≤ 3 minutes)

**Setup before the session starts (5 min):** Nexys programmed (`top_cubesat.bit`), ESP32 running, motor power bank **unplugged**,
laptop on the same Wi-Fi, Mosquitto running (`docker start ccen408-mqtt`), two windows open side by side:
1. the dashboard (`http://<ESP32 IP>` printed on the Serial Monitor, or join `CubeSat-FPGA` and open `http://192.168.4.1`);
2. a terminal with `docker exec ccen408-mqtt mosquitto_sub -t 'ccen408/cubesat/telemetry' | cut -c1-140`.

Switches: SW0, SW1 on (wheels enabled), SW7..4 = `0010` (Kp 32), SW11..8 = `0001` (Kd 4), SW12 off, SW15..13 = `000` (7-seg shows roll).
Press BTNU with the cube still (gyro calibration, LED3 off when done). DAC source = triangle after reset (RGB LED16 white).

| t | Who | Action | What the audience sees | Which requirement |
|---|---|---|---|---|
| 0:00 | Abdulaziz | Point at the terminal and the dashboard header | JSON lines arriving twice per second; dashboard "LIVE", 100 frames/s, CRC errors 0 | UART frame, ESP32 parser, MQTT ≥ 1/s |
| 0:15 | Tarek | Dashboard DAC panel, source triangle | commanded and loopback voltage traces overlap (1 Hz triangle, 0…0.82 V) | DAC output + loopback |
| 0:30 | Tarek | Press **BTNR** until LED16 is red (source = roll); tilt the cube left/right | DAC voltage follows the roll angle; LED on JB2 dims/brightens | bounded angle → DAC (Topic B) |
| 0:50 | Yousef | Cover the LDR with a finger | light bar drops; after 0.1 s **ECLIPSE** (LED6 off, LED17 blue); wheels off on the dashboard; uncover → SUN | XADC + hysteresis FSM, low-power mode |
| 1:10 | Tarek | Tilt the cube past 20° and back to 15° | **TILT ALARM** pill red, clears only below 15° | second hysteresis FSM |
| 1:25 | Abdulaziz | Press **BTND**, then **BTNL** | "injected CRC / sync" counters go 1/0 → 1/1; CRC errors +1, header errors +1; frames keep flowing (resync) | CRC-8, fault injection, recovery |
| 1:45 | Tarek | Flip **SW12** on, wait 1 s, then off | ACC DISAGREE flag (fused roll drifts away from accel roll), both wheels **off**; flag clears after SW12 off | sensor fusion fault detection + policy |
| 2:05 | Abdulaziz | Bring a small magnet (or a motor) near the magnetometer | MAG FAULT flag, yaw continues from the gyro | magnetometer fault fallback |
| 2:15 | Yousef | **Plug in the motor power bank.** Cube calibrated flat (BTNU), tilt it sideways, then forward | wheel B (roll) then wheel A (pitch) spin toward level; flat → both stop; dashboard bars show cmd_a / cmd_b | reaction-wheel control (custom feature) |
| 2:45 | Abdulaziz | Unplug JA1 for a moment | both wheels stop within 0.2 s (watchdog) | safety |
| 2:55 | all | End, unplug the motor power bank | | |

## Fallback plan
- **Wi-Fi fails:** the ESP32 always runs its own access point `CubeSat-FPGA` (password `cubesat123`): connect the laptop to it, open `http://192.168.4.1`.
  MQTT then has no broker: show `docs/evidence/mqtt_log.csv` and its summary instead, and run `python3 tools/telemetry_dump.py` on the USB-UART.
- **Motors misbehave:** keep the power bank unplugged, show the wheel commands on the dashboard bars and the phone video (`docs/evidence/video/`).
- **Board dead:** slides 4–7 contain the logged evidence (loopback plot, 10 000-frame test, latency histogram, ILA captures).
- Keep the dashboard on demo data as a last resort: open `arduino/cubesat_telemetry/dashboard.html` from disk (it shows "DEMO DATA": say so).
