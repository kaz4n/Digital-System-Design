// ============================================================================
// Step 1 top level: send a counting byte 0x00, 0x01, 0x02, ... every 10 ms.
//
// The same serial signal goes to TWO places:
//   - uart_tx_pmod  -> Pmod JA pin 1 -> Arduino Nano ESP32 D0 (RX)
//   - UART_RXD_OUT  -> the Nexys A7 on-board USB-UART -> your laptop
//     (so you can test with a serial terminal even before the Arduino is wired)
//
// Port names match constraints/nexys_a7.xdc. Fill in the TODOs.
// ============================================================================
module top_step1 (
    input  logic CLK100MHZ,      // 100 MHz board clock
    input  logic CPU_RESETN,     // red CPU RESET button, ACTIVE LOW (0 when pressed)
    output logic uart_tx_pmod,   // to Arduino
    output logic UART_RXD_OUT,   // to laptop through the USB cable (name is from the PC's view)
    output logic [1:0] LED       // LED[0] = heartbeat, LED[1] = toggles on every byte sent
);

  // Your UART modules use an active-HIGH reset, the button is active-LOW.
  logic reset;
  assign reset = ~CPU_RESETN;

  // --------------------------------------------------------------------------
  // TODO 1: 10 ms tick.
  //   A counter that counts 0 .. 999_999 (100 MHz * 10 ms = 1_000_000 clocks)
  //   and makes `tick_10ms` high for ONE clock when it wraps.
  // --------------------------------------------------------------------------
  logic tick_10ms;

  // --------------------------------------------------------------------------
  // TODO 2: the byte to send and the handshake with uart_transmitter.
  //   - `send_byte` is the counter value (8 bits).
  //   - On tick_10ms: raise `send_valid`.
  //   - Keep `send_valid` high until the transmitter accepts the byte,
  //     which happens on the clock edge where (send_valid && send_ready) is 1.
  //   - On that edge: drop send_valid and increment send_byte.
  // --------------------------------------------------------------------------
  logic [7:0] send_byte;
  logic       send_valid;
  logic       send_ready;
  logic       tx;

  // --------------------------------------------------------------------------
  // TODO 3: instantiate your uart_transmitter (CLK_HZ = 100_000_000, BAUD = 115_200)
  //   .data(send_byte) .valid(send_valid) .ready(send_ready) .tx(tx)
  // --------------------------------------------------------------------------

  assign uart_tx_pmod = tx;
  assign UART_RXD_OUT = tx;

  // --------------------------------------------------------------------------
  // TODO 4 (optional but very useful when debugging on the board):
  //   LED[0]: blink about twice per second, so you can see the design is running.
  //   LED[1]: toggle every time a byte is accepted.
  // --------------------------------------------------------------------------

endmodule
