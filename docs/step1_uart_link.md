# Step 1: FPGA → Arduino UART link

**Goal:** the FPGA sends a counting byte (0x00, 0x01, 0x02, …) every 10 ms. The Arduino receives it and confirms that no byte is missing or wrong. Everything later travels over this wire, so test it on its own first.

**Status: implemented.** Files:

| File | What |
|---|---|
| [UART Controller/UART_BAUD_GENERATOR_Simple.sv](../UART%20Controller/UART_BAUD_GENERATOR_Simple.sv) | `uart_baud_gen`: 100 MHz, new `restart` input |
| [UART Controller/UART_TX.sv](../UART%20Controller/UART_TX.sv) | `uart_tx` (renamed, logic unchanged) |
| [UART Controller/uart_transmitter.sv](../UART%20Controller/uart_transmitter.sv) | wrapper: baud generator + tx, restarts the baud counter on each byte |
| [top/top_step1.sv](../top/top_step1.sv) | counting-byte sender, 100 bytes/s |
| [constraints/nexys_a7_step1.xdc](../constraints/nexys_a7_step1.xdc) | pins for this test |
| [sim/tb_uart_transmitter.sv](../sim/tb_uart_transmitter.sv) | self-checking testbench |
| [arduino/step1_uart_rx/step1_uart_rx.ino](../arduino/step1_uart_rx/step1_uart_rx.ino) | checks the sequence on the Arduino |

---

## The bug that was fixed: a shortened start bit

The baud generator ticks every 868 clocks (100 MHz / 115200), **all the time**. `uart_tx` went IDLE → START whenever a byte arrived, which can be at **any** moment, and START ended at the next tick:

```
baud tick:    |                 |                 |
              <------ 868 ------><------ 868 ----->
byte arrives:              ^
tx line:  ‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾\_____/ bit0 ...       start bit only ~300 clocks!
```

A real receiver sees the falling edge, waits **half a bit** (434 clocks), and checks that the line is still low. If the start bit is shorter than that, every bit after it is read in the wrong place. Simulating the original code:

```
ERROR byte 1: start bit lasted 730 clocks, expected about 868
ERROR byte 4: start bit lasted 319 clocks, expected about 868
ERROR byte 4: received 0xc0, expected 0x81
FAIL: 15 error(s)
```

**Fix used:** `uart_baud_gen` got a `restart` input that clears its counter. The wrapper pulses it with `valid && ready`, i.e. exactly when `uart_tx` accepts a byte. The next tick then comes one full bit period later:

```
ok    byte 0: 0x55  (start bit 869 clocks)
...
PASS: all 12 bytes received correctly
```

(869 instead of 868: the registered `baud` output adds one clock. Receivers tolerate several percent.)

The alternative would have been a bit-timer *inside* `uart_tx` that restarts on every state change. That's also fine, but it's a bigger change.

---

## Run the testbench (Ubuntu / WSL)
```bash
bash sim/run.sh uart
gtkwave sim/build/uart/tb_uart_transmitter.vcd    # optional
```
The testbench waits a different idle gap before each of the 12 bytes, so it hits every baud phase. A receiver model samples each bit in its middle, like a real UART, and measures the start-bit length. It also scrambles `data` right after the handshake, to check that `uart_tx` copies the byte.

(Verilator's make can't build inside folders with spaces such as `UART Controller`, so `sim/run.sh` builds in `sim/build/`.)

## Build and test on the board
```bash
vivado -mode batch -source vivado/build.tcl -tclargs step1
```
Then program the board: Hardware Manager → open target → program device with `vivado/build_step1/step1.runs/impl_1/top_step1.bit`.

**Without the Arduino:** the same signal also goes to the on-board USB-UART. On Ubuntu that's usually `/dev/ttyUSB1` (`/dev/ttyUSB0` is the JTAG):
```bash
stty -F /dev/ttyUSB1 115200 raw -echo
xxd /dev/ttyUSB1          # 0001 0203 0405 ...
```

**With the Arduino:** wire Pmod JA pin 1 → Nano D0, and JA GND → Nano GND. Upload `arduino/step1_uart_rx`, then open Serial Monitor at 115200:
```
bytes/s: 100   last: 0x3F   total: 1563   seq errors: 0
```

## Step 1 is done when
- [x] testbench prints `PASS` (verified in simulation)
- [ ] the hex dump on the laptop counts up
- [ ] the Arduino shows ~100 bytes/s and **0 seq errors** for a minute
- [ ] pressing CPU RESET restarts the count at 0x00 (exactly 1 sequence error, which is expected)

## Common problems
| Symptom | Likely cause |
|---|---|
| "no data yet" | GND not connected, wrong pin (D0 is RX), or wrong Pmod pin |
| bytes arrive but values are garbage | baud mismatch (`clock_rate` must be 100 MHz) |
| 0 bytes/s, LED0 not blinking | reset stuck active, or bitstream not loaded |
