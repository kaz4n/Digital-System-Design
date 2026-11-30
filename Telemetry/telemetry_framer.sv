// ============================================================================
// telemetry_framer: packs N_WORDS 16-bit values into one UART frame.
//
//   byte 0      : 0xAA            \ sync bytes: the receiver searches for these
//   byte 1      : 0x55            /
//   byte 2      : LEN = 2*N_WORDS   number of payload bytes
//   byte 3 ...  : payload, word 0 low byte, word 0 high byte, word 1 low, ...
//   last byte   : CHK = (LEN + all payload bytes) mod 256
//
// `words` holds word i in bits [16*i +: 16]. It is copied when `send` arrives,
// so the values can't change in the middle of a frame.
// The byte output uses the same valid/ready handshake as uart_transmitter.
// ============================================================================
module telemetry_framer #(
    parameter int N_WORDS = 23
) (
    input  logic                   clk, reset,
    input  logic                   send,          // 1-clock pulse: start a frame (ignored if busy)
    input  logic [N_WORDS*16-1:0]  words,
    output logic [7:0]             data,
    output logic                   valid,
    input  logic                   ready,
    output logic                   busy
);
  localparam int LEN       = 2 * N_WORDS;
  localparam int LAST_IDX  = LEN + 3;            // index of the checksum byte

  logic [N_WORDS*16-1:0]      latched;
  logic [$clog2(LEN+4)-1:0]   idx;               // which byte of the frame
  logic [7:0]                 chk;

  // the byte for the current index
  always_comb begin
    if      (idx == 0)        data = 8'hAA;
    else if (idx == 1)        data = 8'h55;
    else if (idx == 2)        data = 8'(LEN);
    else if (idx == LAST_IDX) data = chk;
    else                      data = latched[(idx - 3) * 8 +: 8];
  end

  always_ff @(posedge clk) begin
    if (reset) begin
      busy <= 1'b0; valid <= 1'b0; idx <= '0; chk <= '0; latched <= '0;
    end else if (!busy) begin
      if (send) begin
        latched <= words;
        idx     <= '0;
        chk     <= 8'(LEN);
        busy    <= 1'b1;
        valid   <= 1'b1;
      end
    end else if (valid && ready) begin           // current byte accepted by the UART
      if (idx >= 3 && idx < LAST_IDX) chk <= chk + data;
      if (idx == LAST_IDX) begin
        valid <= 1'b0;
        busy  <= 1'b0;
      end else begin
        idx <= idx + 1'b1;
      end
    end
  end
endmodule
