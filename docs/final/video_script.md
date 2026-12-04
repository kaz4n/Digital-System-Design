# Demo video: script and recording steps (target 4 min)

**The story in one line:** our cube is a small satellite. The FPGA knows where the cube points, sees the Sun,
works out where it is in its orbit, keeps itself level with reaction wheels, and refuses to act on bad data.
Every scene shows one of these ideas, live.

---

## 1. Before you press record (10 min, once)

**Hardware**
1. Nexys A7 programmed (it keeps the design until power-off). ESP32 plugged into the laptop USB.
2. **Put the cube flat on the table** and press **BTNU** (keep it still ~2 s). This sets the level reference:
   from now on the wheels push the cube back toward this attitude. Do not press BTNC during the video.
3. Switches (set once, then don't touch except SW12 in scene 5):

   | Switch | Position | Meaning |
   |---|---|---|
   | SW0 | up | wheel A (yaw) on |
   | SW1 | up | wheel B (roll, the levelling wheel) on |
   | SW7 | up (SW6..4 down) | Kp = 128 per degree |
   | SW11..8 | down | Kd = 0 |
   | SW12 | down | gyro-fault injection off |
   | SW15..13 | down | 7-seg shows roll |

4. Motor power (5 V USB-C) **unplugged** until scene 6.
5. Light: normal room light on the LDR. Have a small piece of paper/card to cover it.

**Laptop**
1. Mosquitto: `docker start ccen408-mqtt`
2. Browser, full screen (F11): `http://192.168.1.120/` (the dashboard). Zoom so the orbit panel and the
   communication panel both fit (Ctrl + minus).
3. A small terminal in a corner: `docker exec ccen408-mqtt mosquitto_sub -t ccen408/cubesat/telemetry | cut -c1-110`

**Camera**
- Easiest: **one phone on a stand** filming the cube in the front and the laptop screen behind it. One take, no editing.
- Better (optional): also record the laptop screen (press **Print Screen** → choose the screencast/video icon →
  select the whole screen → record; press the stop button in the top bar). Then put the screen video next to the
  phone video in any editor (CapCut, Shotcut, Clipchamp).
- Phone landscape, 1080p, lock focus on the cube. Do a 10 s test clip and check you can read the dashboard numbers.

---

## 2. Script

Speakers: **T** = Tarek, **A** = Abdulaziz, **Y** = Yousef. Say the lines in your own words; keep each scene short.

| Time | Who | Do                                                                                                                                                 | Say (short)                                                                                                                                                                                                                                                                                               | Shows (requirement)                  |
| ---- | --- | -------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------ |
| 0:00 | T   | Hold the cube to the camera, then put it down                                                                                                      | "This is our CubeSat attitude platform. A Nexys A7 FPGA reads an IMU, a magnetometer and a light sensor, controls two reaction wheels, and sends everything to an ESP32 that publishes over Wi-Fi."                                                                                                       | the idea                             |
| 0:20 | A   | Point at the dashboard top bar and the terminal                                                                                                    | "The FPGA sends 100 frames per second with a CRC. Zero bad frames, latency about 3 ms. The ESP32 publishes MQTT twice per second; here are the messages arriving."                                                                                                                                        | UART frame, CRC, MQTT                |
| 0:45 | T   | Slowly tilt and turn the cube; point at the 3-D cube and the angles                                                                                | "The attitude comes from a complementary filter in the FPGA: gyro for fast motion, accelerometer and magnetometer to remove drift."                                                                                                                                                                       | sensors, fixed-point filter          |
| 1:05 | T   | Point at the DAC panel; press **BTNR** until the source is roll; tilt the cube                                                                     | "The roll angle goes out on our DAC, and the XADC reads it back, so the two traces match. The LED gets brighter when we tilt."                                                                                                                                                                            | DAC + loop-back (Topic B)            |
| 1:30 | Y   | **Creative idea: Sun and orbit.** Cover the LDR with the card for ~3 s, uncover ~3 s, cover again ~3 s, uncover                                    | "The light sensor is our Sun sensor. Covering it is the Earth's shadow. The FPGA hysteresis FSM switches to ECLIPSE and the wheels go to low power. From one sunrise to the next the ESP32 measures the orbit period, and now it shows where the satellite is in its orbit." (point at the orbit drawing) | XADC, hysteresis FSM, orbit position |
| 2:10 | T   | Tilt the cube past 20°, then back                                                                                                                  | "A second FSM is the tilt alarm. It turns on above 20° and only clears below 15°, so it does not flicker."                                                                                                                                                                                                | 2nd hysteresis FSM                   |
| 2:25 | A   | Press **BTND**, then **BTNL**                                                                                                                      | "We can inject faults in the link. A corrupted payload and a broken sync byte: the counters go up, the receiver drops those frames and keeps going."                                                                                                                                                      | CRC-8, fault injection               |
| 2:45 | T   | Flip **SW12** up, wait 2 s, flip it down                                                                                                           | "SW12 adds a fake gyro drift. The FPGA compares the filter with the accelerometer, raises ACC DISAGREE and switches the wheels off. When the fault goes away it recovers."                                                                                                                                | sensor fusion fault detection        |
| 3:05 | Y   | **Plug in motor power.** Cube flat: wheels quiet. Tilt it sideways (roll) ~15° and hold; then tilt the other way; then twist it on the table (yaw) | "Our own feature: reaction wheels. The cube was calibrated flat, so that is its target. When we tilt it, wheel B spins in the direction that pushes it back to level, the other way when we tilt the other way. Wheel A holds the heading. The PD controller is in the FPGA."                             | reaction-wheel control               |
| 3:35 | Y   | Cover the LDR while tilted                                                                                                                         | "And in eclipse the wheels stop to save power."                                                                                                                                                                                                                                                           | policy                               |
| 3:45 | A   | Pull the JA1 wire (UART) for a moment                                                                                                              | "If the link is lost the ESP32 stops the motors within 0.2 s."                                                                                                                                                                                                                                            | safety watchdog                      |
| 3:55 | all | Unplug motor power                                                                                                                                 | "Thank you."                                                                                                                                                                                                                                                                                              |                                      |

**Notes for the wheels scene**
- The wheels are small, so they do not lift the cube by themselves. What we show is that each wheel reacts to the
  tilt and spins in the direction that would level the cube (and stops near level). Say it like that.
- Pitch (tilting forward/back) has no wheel in our cube, so tilt **sideways** for wheel B.
- If wheel B spins the wrong way (pushes away from level), flip **SW3** and redo the take.
- If the wheels never stop near level, the reference was set while tilted: put the cube flat and press **BTNU** again.

---

## 3. After recording

1. Watch it once: the dashboard numbers readable? every scene in? under 5 min?
2. Save as `CCEN408_demo.mp4` and put a copy in `docs/evidence/video/` (or link it in the report if it is too big for git).
3. Unplug motor power, put SW0/SW1 down.

## If something goes wrong during the take
- Dashboard not loading: the ESP32 also makes its own Wi-Fi `CubeSat-FPGA` (password `cubesat123`), open `http://192.168.4.1`.
- Orbit panel shows "needs 1 orbit": you need two uncovers (two sunrises); cover/uncover once more.
- TILT ALARM already red with the cube flat: the alarm uses the absolute angle and the sensor board is not perfectly
  vertical. Skip the 2:10 scene (the report covers it) rather than fight it.
- Motors do nothing: check SUN state (uncover LDR), SW0/SW1 up, motor power plugged, and that no fault pill is red.
