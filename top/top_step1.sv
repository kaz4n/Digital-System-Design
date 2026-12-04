// step 1 top (UART link test): send a counting byte 0x00, 0x01, 0x02 ... every 10 ms
// same serial signal go to 2 places: uart_tx_pmod (JA pin 1 -> ESP32 D0) and UART_RXD_OUT (USB-UART -> laptop)
// port names match constraints/nexys_a7_step1.xdc, use arduino/step1_uart_rx to check the link
module top_step1 #(
    parameter int CLK_HZ  = 100_000_000,
    parameter int BAUD    = 115_200,
    parameter int TICK_HZ = 100            // bytes per second
) (
    input  logic CLK100MHZ,      // 100 MHz board clock
    input  logic CPU_RESETN,     // CPU RESET button, active low
    output logic uart_tx_pmod,   // to Arduino
    output logic UART_RXD_OUT,   // to laptop by USB (name is from the PC side)
    output logic [1:0] LED       // LED[0] = heartbeat, LED[1] = toggles on every byte sent
);

  logic clk;
  assign clk = CLK100MHZ;

  // our UART modules use active high reset but the button is active low
  logic reset;
  assign reset = ~CPU_RESETN;

  // 10 ms tick
  localparam int TICK_DIV = CLK_HZ / TICK_HZ;   // 1_000_000 clocks
  logic [$clog2(TICK_DIV)-1:0] tick_cnt;
  logic tick;

  always_ff @(posedge clk) begin
    if (reset) begin
      tick_cnt <= '0;
      tick     <= 1'b0;
    end else if (tick_cnt == TICK_DIV - 1) begin
      tick_cnt <= '0;
      tick     <= 1'b1;
    end else begin
      tick_cnt <= tick_cnt + 1'b1;
      tick     <= 1'b0;
    end
  end

  // byte counter + handshake
  logic [7:0] send_byte;
  logic       send_valid;
  logic       send_ready;
  logic       tx;

  always_ff @(posedge clk) begin
    if (reset) begin
      send_byte  <= 8'h00;
      send_valid <= 1'b0;
    end else begin
      if (send_valid && send_ready) begin      // transmitter took the byte
        send_valid <= 1'b0;
        send_byte  <= send_byte + 1'b1;
      end else if (tick) begin
        send_valid <= 1'b1;                    // hold until accepted
      end
    end
  end

  uart_transmitter #(.CLK_HZ(CLK_HZ), .BAUD(BAUD)) u_uart (
    .clk  (clk),
    .reset(reset),
    .data (send_byte),
    .valid(send_valid),
    .ready(send_ready),
    .tx   (tx)
  );

  assign uart_tx_pmod = tx;
  assign UART_RXD_OUT = tx;

  // LEDs
  logic [25:0] blink_cnt;
  logic        sent_toggle;

  always_ff @(posedge clk) begin
    if (reset) begin
      blink_cnt   <= '0;
      sent_toggle <= 1'b0;
    end else begin
      blink_cnt <= blink_cnt + 1'b1;                       // bit 25 toggles every 0.34 s
      if (send_valid && send_ready) sent_toggle <= ~sent_toggle;
    end
  end

  assign LED[0] = blink_cnt[25];
  assign LED[1] = sent_toggle;

endmodule
