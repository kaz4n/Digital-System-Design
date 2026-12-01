# How the FPGA design works

A tour of each block, in the order data flows through them. Every block has its own testbench in `sim/`. Run `bash sim/run.sh <name>` and read the testbench next to the module.

```
            I2C (100 kHz)                 200 Hz samples
 MPU6050 ─┐                ┌──────────────┐  ax..gz,mx..mz  ┌────────────────┐ roll,pitch,yaw ┌──────────────────┐ cmd_a/b ┌──────────┐
 QMC5883 ─┴── i2c_master ◄─┤ sensor_reader├───────────────►│ attitude_filter├──────────────►│attitude_controller├──── cmd_a/b go out in the telemetry
                            └──────────────┘                 │ (CORDIC + CF)  │                └──────────────────┘         └──────────┘
 LDR ── XADC ── light_sensor ─────────────────┐             └───────┬────────┘
                                               ▼                     ▼
                                   telemetry_framer (50 Hz) ── uart_transmitter ── ESP32 ─┬─ Wi-Fi ── browser
                                                                                          └─ PWM ── motor driver
```

---

## 1. `uart_transmitter` (your baud generator + uart_tx)
**What changed from your version:** the baud generator got a `restart` input. It is pulsed when a byte is accepted, so the start bit always lasts exactly one bit period. Before, it could be cut short (see [step1_uart_link.md](step1_uart_link.md)). The modules were renamed to `uart_baud_gen` / `uart_tx`, and the clock default is now 100 MHz.

**Handshake used everywhere:** the sender raises `valid` and keeps `data` steady. The byte moves on the clock edge where `valid && ready`.

## 2. `i2c_master`: one I2C command at a time
I2C has two wires that are only ever **pulled low** or **released** (a resistor pulls them high). The FPGA never drives a 1, which is why the top level has `assign SDA = sda_low ? 0 : 'z`.

Each bit is split into 4 quarters. The master changes SDA while SCL is low (quarter 0), raises SCL, samples SDA in the middle of the high time (quarter 2), then pulls SCL low again. START and STOP are the two cases where SDA changes while SCL is **high**:
- START: SDA falls.
- STOP: SDA rises.

Commands: `START`, `WRITE` (send 8 bits, read the ACK), `READ` (read 8 bits, send ACK or NACK), `STOP`.

## 3. `sensor_reader`: the job list
A state machine that strings commands together into transactions:
- **Write a register:** `START, 0x68+W, reg, value, STOP`
- **Read registers:** `START, 0x68+W, 0x3B, START, 0x68+R, 14 × READ, STOP`. The MPU6050 auto-increments the register number, so one read gets accel, temperature and gyro.

After reset it waits 100 ms, wakes the MPU6050 (it powers up asleep!), sets its low-pass filter, and configures the magnetometer. Then, 200 times a second, it reads 14 + 6 bytes and puts the bytes back together into 16-bit values. The MPU6050 is high-byte-first; the QMC5883L is low-byte-first. If a device doesn't ACK its address, `mpu_ok` / `mag_ok` goes low.

## 4. `cordic_atan2`: angles without a divider or multiplier
To turn the accelerometer reading into an angle we need `atan2(y, x)`. CORDIC rotates the vector (x, y) towards the x axis in 16 smaller and smaller steps. Step *i* rotates by ±atan(2⁻ⁱ) degrees, and that rotation only needs **shifts and adds**:

```
x' = x ∓ (y >>> i)
y' = y ± (x >>> i)
angle += ± atan_table[i]
```

When y reaches 0, the sum of the steps is the angle, and x is the vector length × 1.6468 (the "CORDIC gain"). It is used for:
- `acc_roll  = atan2(ay, az)`
- `acc_pitch = atan2(−ax, √(ay²+az²))`. The √ comes for free: it's the x left over from the roll calculation, multiplied by 1/1.6468 using your `fp_mult`.
- `mag_yaw   = atan2(−my, mx)`

Accuracy is about 0.002°.

## 5. `attitude_filter`: complementary filter
- The **gyro** is smooth but drifts: integrating `angle += rate × dt` adds up its small errors forever.
- The **accelerometer / magnetometer** don't drift, but they are noisy and get confused by shaking.

The complementary filter keeps the best of both:

```
pred  = angle + rate × dt                 (follow the gyro)
angle = pred + (acc_angle − pred) / 64    (slowly pull towards the accelerometer)
```

Dividing by 64 is `>>> 6`, so no divider is needed. Each sample corrects 1/64 of the error: with 200 samples/s that is a time constant of about 0.3 s.

**Fixed-point formats** (this is where your modules are used):

| Signal | Format | Why |
|---|---|---|
| raw sensor | Q16.0 (int16) | what the chip gives |
| angles inside | **Q16.16** (32-bit) | the gyro adds tiny steps (0.00004° per gyro count per sample) that would vanish in fewer fraction bits |
| `rate × dt` | `fp_mult`: Q17.0 × UQ(−14).32 → Q16.16 | dt/131 = 3.8·10⁻⁵ needs 32 fraction bits to be accurate |
| telemetry angles | **Q9.7** (16-bit) via `fixed_point_converter` | ±256° range, 0.008° steps, half the bytes; round-half-even + saturation from your converter |

**Gyro calibration:** after reset, 256 samples are averaged with the cube still. That average is the gyro's bias (its reading when not moving), and it is subtracted from then on. Angles also wrap to ±180°, so yaw can go round and round.

## 6. `attitude_controller`: PD control
```
err = target − angle       (wrapped: from 170° to −170° is +20°, not −340°)
cmd = Kp·err − Kd·rate     (limited to ±4095)
```
- **P** pushes back towards the target.
- **D** uses the gyro rate to brake before overshooting. Using the rate directly is cleaner than differentiating the error.

Both multiplications use your `fp_mult` with saturation. Gains come from switches, so you can tune without rebuilding.

**The motors hang off the ESP32, not the FPGA.** `cmd_a` / `cmd_b` (and the "wheel enabled" status bits) go out in every telemetry frame, 50 times a second. The motor driver is an L9110S, which has two inputs per motor and no enable pin. The ESP32 puts a 20 kHz PWM with duty |cmd| / 4 on input IA when cmd > 0, or on IB when cmd < 0, and holds the other input low. If no good frame arrives for 200 ms it stops both wheels, so unplugging or reprogramming the FPGA can't leave a wheel running. 50 Hz is plenty for a reaction wheel: the wheel and the cube react far slower than 20 ms.

## 7. `light_sensor`: XADC
The Artix-7 has a 12-bit, 1 MSPS ADC built in. It is instantiated directly (no Vivado wizard needed) in **single channel, continuous** mode on auxiliary input 3. Every time a conversion finishes (`EOC`), its result register (DRP address 0x13) is read. A small filter `avg += (new − avg)/16` smooths the reading. In Verilator simulation, a ramp replaces the XADC.

## 8. `telemetry_framer`
At 50 Hz it copies all 23 values (so they can't change halfway through a frame) and sends `AA 55 LEN payload CHK` through the UART. The format is in [telemetry_frame.md](telemetry_frame.md).

## 9. `cubesat_core` / `top_cubesat`
`cubesat_core` wires everything together and adds:
- input synchronisers for the switches and buttons
- the target register (set by BTNC, and automatically when calibration ends)
- motor safety: commands are 0 (and the enable bits clear) while calibrating or if the MPU6050 isn't answering
- LEDs

`top_cubesat` only adds the pins: tri-state I2C, reset synchroniser, and the copy of the UART to the USB port. There are no motor pins on the FPGA.

---

## Ideas for parts to (re)do yourself
These are self-contained and have a testbench waiting:
- **UART receiver on the FPGA**, so the dashboard can send a target angle or gains (extend `telemetry_frame.md` with a command frame).
- **Accelerometer trust:** skip the accelerometer correction when |a| is far from 1 g, i.e. while the cube is being shaken.
- **Tilt-compensated heading:** rotate (mx, my, mz) by roll/pitch before the yaw `atan2`, using a second CORDIC in rotation mode.
- **Pipelined CORDIC** (one result per clock) instead of the iterative one. Good practice, even though it isn't needed at 200 Hz.
