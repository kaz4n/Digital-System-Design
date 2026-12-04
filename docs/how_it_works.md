# How the FPGA design works

A tour of each block, in the order data flows through them. Every block has its own testbench in `sim/`. Run `bash sim/run.sh <name>` and read the testbench next to the module.

```
            I2C (390 kHz)                 500 Hz samples
 MPU6500 ─┐                ┌──────────────┐  ax..gz,mx..mz  ┌────────────────┐ roll,pitch,yaw ┌──────────────────┐ cmd_a/b ┌──────────┐
 QMC5883 ─┴── i2c_master ◄─┤ sensor_reader├───────────────►│ attitude_filter├──────────────►│attitude_controller├──── cmd_a/b go out in the telemetry
                            └──────────────┘                 │ (CORDIC + CF)  │                └──────────────────┘         └──────────┘
 LDR ── XADC ── light_sensor ─────────────────┐             └───────┬────────┘
                                               ▼                     ▼
                                   telemetry_framer (100 Hz) ─ uart_transmitter ── ESP32 ─┬─ Wi-Fi ── browser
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
- **Read registers:** `START, 0x68+W, 0x3B, START, 0x68+R, 14 × READ, STOP`. The MPU6500 (same register map as the MPU6050) auto-increments the register number, so one read gets accel, temperature and gyro.

After reset it waits 100 ms, wakes the MPU6500 (it powers up asleep!), sets its low-pass filter, and configures the magnetometer. Then, 500 times a second, it reads 14 + 6 bytes and puts the bytes back together into 16-bit values. The MPU is high-byte-first; the QMC5883L is low-byte-first. If a device doesn't ACK its address, `mpu_ok` / `mag_ok` goes low.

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
angle = pred + (acc_angle − pred) / 128   (slowly pull towards the accelerometer)
```

Dividing by 128 is `>>> 7` (K_ACC = 7), so no divider is needed. Each sample corrects 1/128 of the error: with 500 samples/s that is a time constant of about 0.26 s.

**Fixed-point formats** (this is where your modules are used):

| Signal | Format | Why |
|---|---|---|
| raw sensor | Q16.0 (int16) | what the chip gives |
| angles inside | **Q16.16** (32-bit) | the gyro adds tiny steps (0.00004° per gyro count per sample) that would vanish in fewer fraction bits |
| `rate × dt` | `fp_mult`: Q17.0 × UQ(−14).32 → Q16.16 | dt/131 = 1.5·10⁻⁵ (dt = 2 ms) needs 32 fraction bits to be accurate |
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

**The motors hang off the ESP32, not the FPGA.** `cmd_a` / `cmd_b` (and the "wheel enabled" status bits) go out in every telemetry frame, 100 times a second. The motor driver is an L9110S, which has two inputs per motor and no enable pin. The ESP32 puts a 2 kHz PWM (the L9110S is too slow for 20 kHz) on input IA when cmd > 0, or on IB when cmd < 0, and holds the other input low. The duty is 60 % … 80 % for |cmd| = 40 … 4095 (the geared motors need about 60 % to start; below 40 counts the wheel is off). If no good frame arrives for 200 ms it stops both wheels, so unplugging or reprogramming the FPGA can't leave a wheel running. 100 Hz is plenty for a reaction wheel: the wheel and the cube react far slower than 10 ms.

## 7. XADC path, moving average and the FSMs
The Artix-7 has a 12-bit, 1 MSPS ADC built in, instantiated directly (no wizard). In Verilator simulation a stub produces the conversion stream.
- `xadc_reader` runs the XADC in **continuous sequence mode** over VAUX3 (LDR) and VAUX10 (DAC loopback). Every conversion result is read through the DRP port at EOC (DADDR = CHANNEL).
- `light_sensor` keeps the newest conversion of each channel and takes one sample of each at **1 kHz** (a clock enable, not a gated clock). `sample_valid` pulses for one clock when `light_raw`, `light` (16-sample moving average) and `dac_meas` are new.
- `moving_average`: running sum `sum += new − oldest`, output `sum >> 4`. UQ12.0 in and out; the 16-bit sum cannot overflow (16 × 4095 < 65536). A step settles in exactly 16 samples (16 ms).
- `hysteresis_fsm` (two states, T_LO < T_HI, optional dwell) is used twice: **SUN/ECLIPSE** on the filtered light (500 / 250, 100 ms dwell; ECLIPSE switches the wheels off = low-power mode) and the **tilt alarm** on max(|roll|, |pitch|) (20° / 15°).

## 7b. DAC
- `dac_source` picks the source (BTNR): roll angle (±90° → 0..4095), light, wheel A command, or a 1 Hz triangle, and saturates to 0..4095. A new code every 1 ms.
- `pwm_dac`: 12-bit PWM at 25 MHz / 4096 = 6.1 kHz on JB1, the new duty is loaded only at the end of a period. An RC filter makes it a voltage, which VAUX10 reads back.
- `da2_driver`: the Pmod DA2 protocol (SYNC low, 16 SCLK, 4 zero bits + 12 data bits, MSB first, DIN changes on the rising edge, the DAC samples on the falling edge), 6.25 MHz SCLK, both channels, inputs clamped to 0..4095. Its pins are on JC.

## 7c. `fault_monitor`: sensor cross-checks and the fault policy
| Check | Flag | What the design does |
|---|---|---|
| \|acc angle − fused angle\| > 10° for 0.2 s | ACC_DISAGREE | wheels off until it is < 5° for 0.2 s |
| magnetometer NACK or \|m\| out of band | MAG_FAULT | `attitude_filter` gets `mag_ok = 0`: yaw from the gyro only |
| \|a\| outside 0.6 … 1.3 g | SHAKE | `acc_trust = 0`: no accelerometer correction while shaking |
| MPU NACK or no sample for 50 ms | IMU_FAULT | wheels off |

**SW12** adds a +50 °/s bias to the gyro x reading inside the FPGA (a "gyro bias jump"). The fused roll drifts until the complementary filter balances it at about 50 °/s × 0.32 s ≈ 16° away from the accelerometer roll, so ACC_DISAGREE is raised after 0.2 s and the wheels stop. Switch it off and the flag clears.

## 8. `telemetry_framer`
At 100 Hz it copies all 31 values (so they can't change halfway through a frame) and sends `AA 55 LEN payload CRC8` through the UART. CRC-8 uses polynomial 0x07 over LEN + payload. BTND / BTNL corrupt the next frame on purpose (fault injection). The format is in [telemetry_frame.md](telemetry_frame.md).

## 9. `cubesat_core` / `top_cubesat`
`cubesat_core` wires everything together and adds:
- input synchronisers for the switches and buttons
- the target register (set by BTNC, and automatically when calibration ends)
- motor safety: commands are 0 (and the enable bits clear) while calibrating or if the MPU6500 isn't answering
- LEDs

`top_cubesat` only adds the pins: tri-state I2C, reset synchroniser, and the copy of the UART to the USB port. There are no motor pins on the FPGA.

---

## Ideas for parts to (re)do yourself
These are self-contained and have a testbench waiting:
- **UART receiver on the FPGA**, so the dashboard can send a target angle or gains (extend `telemetry_frame.md` with a command frame).
- **Accelerometer trust:** skip the accelerometer correction when |a| is far from 1 g, i.e. while the cube is being shaken.
- **Tilt-compensated heading:** rotate (mx, my, mz) by roll/pitch before the yaw `atan2`, using a second CORDIC in rotation mode.
- **Pipelined CORDIC** (one result per clock) instead of the iterative one. Good practice, even though it isn't needed at 500 Hz.
