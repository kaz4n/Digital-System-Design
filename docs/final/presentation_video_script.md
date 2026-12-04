# CubeSat Attitude Platform · Presentation script

Use the 13-slide CCEN408 deck. Read the quoted lines aloud. The timestamps are slide-change cues, and the italic text is a visual cue. Aim for about 125 words per minute, with a breath between slides.

### 0:00–0:22 · Slide 1 · Tarek Alhafez

> If I tilt this cube, how does it know which way to push back? That was the question behind our project. Our goal was to measure the cube’s orientation, calculate a response on the FPGA, and show both the measurement and the response live on a dashboard.

### 0:22–0:52 · Slide 2 · Abdulaziz Alameri

*Trace the two connections on the architecture diagram.*

> I built the two links you can see here. On the left, I²C connects the motion sensors to the Nexys A7 FPGA. On the right, UART connects the FPGA to the Arduino Nano ESP32. The FPGA calculates the wheel commands. The ESP32 receives those commands, drives the motors, and sends telemetry over Wi-Fi. That lets us watch the controller while it runs.

### 0:52–1:23 · Slide 3 · Tarek

*Follow the motion-sensor path, then point to the light-sensor path.*

> We read the motion sensor five hundred times a second. The gyro tells us how fast the cube is turning, but small errors build up over time. I combined it with accelerometer and magnetometer readings to estimate roll, pitch, and yaw. The controller uses those estimates to command the wheels. Above that, a separate path smooths the light readings before the state machine acts on them.

### 1:23–1:48 · Slide 4 · Tarek

> How did we check the output voltage? We sent out a pulse-width-modulated signal, smoothed it with a resistor and capacitor, and wired the output back into the FPGA’s analog input. The plot shows that the voltage followed the commanded ramp. A second measurement with the ESP32 agreed within three point six percent.

### 1:48–2:20 · Slide 5 · Yousef Alawadi

*Point to the light sensor, then to the orbit display.*

> I worked on the light-dependent resistor, or LDR. Covering it with my hand represents the cube entering Earth’s shadow. Separate thresholds for entering and leaving eclipse keep small changes in room light from toggling the wheels. In eclipse, the wheels stop to save power. After two simulated sunrises, the dashboard uses the time between them to estimate progress around our model orbit.

### 2:20–2:53 · Slide 6 · Abdulaziz

*Point to the frame diagram and the two frame counts.*

> My UART link carries one hundred frames per second. Each frame starts with two recognizable bytes and ends with a CRC, which lets the receiver check for corruption. We deliberately damaged payload bytes and frame headers. On the board, the receiver rejected all nineteen injected errors and recovered. In the loss test, the ESP32 received all twenty-one thousand and sixteen frames, and the laptop received all twenty-one thousand and four in its own capture.

### 2:53–3:20 · Slide 7 · Tarek

> How fast did it respond? The FPGA sampled the analog input and updated the output one thousand times per second. The longest measured delay from a motion sample to a valid frame at the ESP32 was seven point six milliseconds, inside our ten-millisecond target. All fourteen testbenches passed. The integration test decoded eighty-three valid frames and checked that a sensor fault disabled the wheels.

### 3:20–3:45 · Slide 8 · Tarek

*Point to the fault indicator and wheel commands on the dashboard image.*

> My dashboard shows how a sensor fault affects the wheels. For example, one switch injects a bias into the gyro. When the estimated tilt disagrees with the accelerometer long enough, the FPGA raises a fault and disables the wheels. You can see both changes in the same telemetry stream.

### 3:45–4:20 · Slide 9 · Yousef

*Point to the wheel placement, then to the two curves.*

> I designed the 3D CubeSat body and wired the motors. One wheel acts on pitch and the other on roll. When a motor speeds up its wheel, the cube feels a torque in the opposite direction. On the bench, we tilted the cube and checked that the wheel responded in the restoring direction. The curves here are from simulation. Adding gyro-rate feedback reduced the overshoot from about eight tenths of a degree to just under three tenths.

### 4:20–4:50 · Slide 10 · Tarek

*From PWM pulses to a triangle wave. Point to the scope capture, then the measurement beside it.*

> We captured the signal twice. On the left, the FPGA pin switches at 6.104 kilohertz. The controller varies how long each pulse stays high. On the right, the resistor and capacitor smooth those pulses into the commanded triangle. We used the scope for timing and shape, and a separate ADC for amplitude. It measured 676 millivolts peak to peak.

### 4:50–5:22 · Slide 11 · Tarek

*How the cube recognizes eclipse. Point to the scope capture, then the measurement beside it.*

> Yousef’s light sensor lets us simulate an eclipse with a flashlight and a cover. If we counted every crossing of 500 as a state change, we would count 86 in one minute. Our FPGA uses a moving average, separate entry and exit thresholds, and a short dwell time. It registered eight changes. That gives the wheel controller a stable signal for eclipse shutdown.

### 5:22–5:55 · Slide 12 · Tarek

*How a tilt reaches the motor. Point to the scope capture, then the measurement beside it.*

> The scope tells us the motor driver is switching. To check the command direction, we tilted the cube by hand and logged the angle error alongside each command. In this run the derivative gain was zero, so command sign should follow error sign. It did, in every enabled frame on both axes. This bench test checks direction. The curves Yousef showed earlier measure settling in simulation.

### 5:55–6:35 · Slide 13 · All three

*Keep the team slide visible through both handoffs.*

> **Abdulaziz:** I connected the sensors to the FPGA over I²C and the FPGA to the ESP32 over UART.

> **Yousef:** I designed the cube, wired the motors, and worked on the LDR that lets us demonstrate sunlight and eclipse on the bench.

> **Tarek:** I developed the project concept, the calculations and state machines, integrated the system, and built the dashboard. Together, we traced a physical tilt from the sensor to the wheel’s response.

> **Tarek:** Thank you for watching.

*Hold the team slide until 6:35.*
