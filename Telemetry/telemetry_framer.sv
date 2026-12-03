// ============================================================================
// telemetry_framer: packs N_WORDS 16-bit values into one UART frame.
//
//   byte 0      : 0xAA            \ sync bytes: the receiver searches for these
//   byte 1      : 0x55            /
//   byte 2      : LEN = 2*N_WORDS   number of payload bytes
//   byte 3 ...  : payload, word 0 low byte, word 0 high byte, word 1 low, ...
//   last byte   : CRC-8 over LEN + payload
//                 polynomial 0x07 (x^8+x^2+x+1), init 0x00, MSB first, no final
//                 XOR ("CRC-8/SMBUS", check value crc8("123456789") = 0xF4).
//                 One byte is processed per accepted UART byte (8 shift/XOR
//                 steps, combinational, far below one 40 ns clock).
//
// `words` holds word i in bits [16*i +: 16]. It is copied when `send` arrives,
// so the values can't change in the middle of a frame.
// The byte output uses the same valid/ready handshake as uart_transmitter.
//
// Fault injection (for the robustness tests; both sampled at `send`):
//   inject_crc  : the first payload byte goes out with bit 0 flipped, but the
//                 CRC is computed on the correct byte -> receiver must reject it
//   inject_sync : the second sync byte goes out as 0x54 instead of 0x55
//                 -> receiver must not lock on and must resync on the next frame
// ============================================================================
module telemetry_framer #(
    parameter int N_WORDS = 23
) (
    input  logic                   clk, reset,
    input  logic                   send,          // 1-clock pulse: start a frame (ignored if busy)
    input  logic [N_WORDS*16-1:0]  words,
    input  logic                   inject_crc,
    input  logic                   inject_sync,
    output logic [7:0]             data,
    output logic                   valid,
    input  logic                   ready,
    output logic                   busy
);
  localparam int LEN       = 2 * N_WORDS;
  localparam int LAST_IDX  = LEN + 3;            // index of the CRC byte

  function automatic logic [7:0] crc8_byte(input logic [7:0] crc, input logic [7:0] b);
    logic [7:0] c;
    c = crc ^ b;
    for (int i = 0; i < 8; i++) c = c[7] ? ((c << 1) ^ 8'h07) : (c << 1);
    return c;
  endfunction

  logic [N_WORDS*16-1:0]      latched;
  logic [$clog2(LEN+4)-1:0]   idx;               // which byte of the frame
  logic [7:0]                 crc, pay_byte;
  logic                       inj_crc, inj_sync;

  assign pay_byte = latched[(idx - 3) * 8 +: 8];

  // the byte for the current index
  always_comb begin
    if      (idx == 0)        data = 8'hAA;
    else if (idx == 1)        data = inj_sync ? 8'h54 : 8'h55;
    else if (idx == 2)        data = 8'(LEN);
    else if (idx == LAST_IDX) data = crc;
    else                      data = pay_byte ^ {7'd0, inj_crc && idx == 3};
  end

  always_ff @(posedge clk) begin
    if (reset) begin
      busy <= 1'b0; valid <= 1'b0; idx <= '0; crc <= '0; latched <= '0;
      inj_crc <= 1'b0; inj_sync <= 1'b0;
    end else if (!busy) begin
      if (send) begin
        latched  <= words;
        idx      <= '0;
        crc      <= crc8_byte(8'h00, 8'(LEN));
        inj_crc  <= inject_crc;
        inj_sync <= inject_sync;
        busy     <= 1'b1;
        valid    <= 1'b1;
      end
    end else if (valid && ready) begin           // current byte accepted by the UART
      if (idx >= 3 && idx < LAST_IDX) crc <= crc8_byte(crc, pay_byte);   // CRC of the TRUE byte
      if (idx == LAST_IDX) begin
        valid <= 1'b0;
        busy  <= 1'b0;
      end else begin
        idx <= idx + 1'b1;
      end
    end
  end
endmodule
