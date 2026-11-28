# Step 1: FPGA → Arduino UART link

**Goal:** the FPGA sends a counting byte (0x00, 0x01, 0x02, …) every 10 ms. The Arduino receives it and confirms that no byte is missing or wrong.

The link is tested first because everything later (sensor data, angles, the dashboard) travels over this wire. If the link has a bug, every later step looks broken.

```
 Nexys A7                                   Arduino Nano ESP32
 ┌──────────────────────────┐   JA1 → D0   ┌────────────────────┐   USB
 │ top_step1                │─────────────▶│ step1_uart_rx.ino  │──────▶ Serial Monitor
 │  counter ─▶ uart_transmitter            │                    │
 │              ├ uart_baud_gen            └────────────────────┘
 │              └ uart_tx   │   GND ─ GND
 │                          │─── USB-UART ──▶ laptop (optional direct test)
 └──────────────────────────┘
```

---

## Part A: fix the UART modules (you)

### A1. Rename the modules
Both files currently say `module circuit`. Two modules with the same name cannot be compiled together.
- `UART_BAUD_GENERATOR_Simple.sv` → `module uart_baud_gen`
- `UART_TX.sv` → `module uart_tx`

### A2. Clock rate
The Nexys A7 clock is **100 MHz**, so `clock_rate = 100_000_000`. At 115200 baud that gives
`clk_divisor = 100_000_000 / 115_200 = 868` clocks per bit. It fits in your 16-bit counter.

### A3. The start-bit bug (the important one)

The baud generator runs **all the time**: it ticks every 868 clocks, whether or not anything is being sent.
`uart_tx` goes IDLE → START when a byte arrives, which can be at **any** moment. START ends at the next `baud` tick:

```
baud tick:    |                 |                 |                 |
              <------ 868 ------><------ 868 ----->
byte arrives:              ^
tx line:  ‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾\_____/ bit0  ...       start bit is only ~300 clocks!
```

A real receiver sees the falling edge, waits **half a bit** (434 clocks), and checks that the line is still low. If the start bit was shorter than that, the receiver reads the wrong bit and every bit after it lands in the wrong place. The data bits and stop bit are fine because they always start on a tick. Only the start bit gets cut short.

Simulating your current logic shows exactly this:
```
ERROR byte 1: start bit lasted 730 clocks, expected about 868
ERROR byte 4: start bit lasted 319 clocks, expected about 868
ERROR byte 4: received 0xc0, expected 0x81
```

**The fix:** the start bit has to last a full 868 clocks. Choose one:

- **Option 1 (smallest change):** give `uart_baud_gen` a `restart` input that clears its counter, like reset does but only for the counter. Pulse it when `uart_tx` accepts a byte (`valid && ready`). Then the first tick comes exactly 868 clocks after the start bit begins.
- **Option 2 (common in textbooks):** remove the shared baud generator. Put a small counter *inside* `uart_tx` that resets to 0 on every state change and counts to 867. This is a little more code, but the transmitter no longer depends on anything outside it.

Either one is fine. Option 1 is the quickest.

### A4. Wrapper module `uart_transmitter`
Create `UART Controller/uart_transmitter.sv`. It just connects your two modules, so the rest of the project (and the testbench) sees a single clean interface:

```systemverilog
module uart_transmitter #(
    parameter int CLK_HZ = 100_000_000,
    parameter int BAUD   = 115_200
) (
    input  logic       clk, reset,   // reset active-high
    input  logic [7:0] data,
    input  logic       valid,        // sender: "I have a byte"
    output logic       ready,        // transmitter: "I can take one"
    output logic       tx            // serial line, idle = 1
);
    // instantiate uart_baud_gen and uart_tx here
endmodule
```

**Handshake rule (used everywhere in this project):** a byte is transferred on the clock edge where `valid && ready` are both 1. The sender keeps `valid` high (and `data` steady) until that happens.

---

## Part B: run the testbench (Ubuntu)

```bash
cd "UART Controller"
bash run_tb.sh
gtkwave tb_uart_transmitter.vcd     # optional: look at tx, baud, state
```

What it does: it sends 12 bytes with a different idle gap before each one (to hit every possible baud phase). A receiver model samples each bit in its middle, like a real UART. It also measures the start-bit length.

**Before the fix** you'll see the errors shown above. **After the fix:**
```
ok    byte 0: 0x55  (start bit 869 clocks)
...
PASS: all 12 bytes received correctly
```
(869 instead of 868 is fine: it's one clock from the registered `baud` output. A receiver tolerates several percent.)

The testbench also scrambles `data` right after the handshake, so it checks that your `uart_tx` copies the byte instead of reading `data` live.

---

## Part C: top level (you)

Fill in the TODOs in [`top/top_step1.sv`](../top/top_step1.sv):
1. A 10 ms tick: count 0 … 999_999 and pulse `tick_10ms` for one clock.
2. On the tick, raise `send_valid`. Drop it and increment `send_byte` on the edge where `send_valid && send_ready`.
3. Instantiate `uart_transmitter`.
4. LEDs: a heartbeat blink, plus a toggle on every byte sent.

The reset button (`CPU_RESETN`) is **active low**. The skeleton already inverts it for you.

---

## Part D: Vivado and the board

1. New RTL project, part **xc7a100tcsg324-1** (Nexys A7-100T) or **xc7a50ticsg324-1L** (-50T).
2. Add sources: `top/top_step1.sv`, `UART Controller/uart_transmitter.sv`, `UART_TX.sv`, `UART_BAUD_GENERATOR_Simple.sv`.
   Do **not** add the testbench as a design source.
3. Add constraints: `constraints/nexys_a7.xdc`. Set `top_step1` as top.
4. Generate bitstream → program the device.

**Quick check without the Arduino.** The same signal also goes to the on-board USB-UART. On Ubuntu the board shows up as two ports, usually `/dev/ttyUSB0` (JTAG) and `/dev/ttyUSB1` (UART):
```bash
stty -F /dev/ttyUSB1 115200 raw -echo
xxd /dev/ttyUSB1
```
You should see the hex values counting up: `0001 0203 0405 ...`. On Windows, any serial terminal that shows hex works (RealTerm, or PuTTY in raw mode).

---

## Part E: Arduino

**Wiring** (both boards are 3.3 V logic, so they connect directly):

| Nexys A7 | Arduino Nano ESP32 |
|---|---|
| Pmod JA pin 1 (`uart_tx_pmod`) | D0 (RX0) |
| Pmod JA pin 5 (GND) | GND |

Pmod JA pin 1 is the top-row pin farthest from the GND/3V3 pair. The top row reads 1 2 3 4 GND 3V3.

**Upload** [`arduino/step1_uart_rx/step1_uart_rx.ino`](../arduino/step1_uart_rx/step1_uart_rx.ino) (board: "Arduino Nano ESP32") and open Serial Monitor at 115200:
```
bytes/s: 100   last: 0x3F   total: 1563   seq errors: 0
```

---

## Step 1 is done when
- [ ] testbench prints `PASS`
- [ ] the hex dump on the laptop counts up
- [ ] the Arduino shows ~100 bytes/s and **0 seq errors** for a minute
- [ ] pressing CPU RESET restarts the count at 0x00 (you'll see exactly 1 sequence error, which is expected)

## Common problems
| Symptom | Likely cause |
|---|---|
| "no data yet" | GND not connected, wrong pin (D0 is RX), or wrong Pmod pin in XDC |
| bytes arrive but values are garbage | baud mismatch (check `clock_rate` = 100 MHz), or start-bit bug still there |
| ~100 bytes/s but frequent sequence errors | start-bit bug (it only happens at some baud phases, so it looks random) |
| 0 bytes/s, LED heartbeat not blinking | reset stuck active (check the active-low inversion) |
