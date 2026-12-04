// serial driver for Pmod DA2 (2x DAC121S101, 12 bit, same SYNC and SCLK, DIN for each)
// one transfer = 16 SCLK while SYNC low, MSB first: 2 dont care bits, 2 power down bits (00 = normal), 12 bit code
// DAC take DIN on the falling edge of SCLK, so DIN change when SCLK is high. SCLK idle high
// SCLK = CLK/(2*HALF), HALF = 2 gives 6.25 MHz (max is 30 MHz). transfer = 72 clocks = 2.9 us
// value is clamped to 0..4095 so a wrong command cannot wrap (-1 would be 4095 otherwise)
// handshake: sender hold value_* and in_valid, we take them when in_valid && in_ready
module da2_driver #(
    parameter int HALF = 2                 // clocks in half SCLK period
) (
    input  logic               clk, reset,
    input  logic               in_valid,
    output logic               in_ready,
    input  logic signed [15:0] value_a, value_b,
    output logic               sync_n,     // Pmod DA2 pin 1
    output logic               dina,       // pin 2
    output logic               dinb,       // pin 3
    output logic               sclk,       // pin 4
    output logic [11:0]        code_a, code_b   // last codes sent, for telemetry
);
  function automatic logic [11:0] clamp12(input logic signed [15:0] v);
    if (v < 0)          return 12'd0;
    else if (v > 4095)  return 12'd4095;
    else                return v[11:0];
  endfunction

  typedef enum logic [1:0] { IDLE, SHIFT, GAP } state_t;
  state_t      st;
  logic [15:0] sh_a, sh_b;
  logic [3:0]  nbit;                       // bits the DAC already took
  logic [$clog2(4*HALF+1)-1:0] t;

  assign in_ready = (st == IDLE);
  assign dina     = sh_a[15];
  assign dinb     = sh_b[15];

  always_ff @(posedge clk) begin
    if (reset) begin
      st <= IDLE; sync_n <= 1'b1; sclk <= 1'b1; sh_a <= '0; sh_b <= '0;
      nbit <= '0; t <= '0; code_a <= '0; code_b <= '0;
    end else begin
      case (st)
        IDLE: if (in_valid) begin
          sh_a   <= {4'b0000, clamp12(value_a)};
          sh_b   <= {4'b0000, clamp12(value_b)};
          code_a <= clamp12(value_a);
          code_b <= clamp12(value_b);
          sync_n <= 1'b0;                  // SCLK high here, frame start
          nbit   <= '0;
          t      <= '0;
          st     <= SHIFT;
        end

        SHIFT: begin
          t <= t + 1'b1;
          if (t == $bits(t)'(HALF - 1)) sclk <= 1'b0;          // falling edge, DAC take DIN
          if (t == $bits(t)'(2*HALF - 1)) begin                // rising edge, next bit
            sclk <= 1'b1;
            t    <= '0;
            nbit <= nbit + 1'b1;
            if (nbit == 4'd15) begin                           // all 16 bits sent
              sync_n <= 1'b1;
              st     <= GAP;
            end else begin
              sh_a <= {sh_a[14:0], 1'b0};
              sh_b <= {sh_b[14:0], 1'b0};
            end
          end
        end

        GAP: begin                                             // keep SYNC high at least 2 SCLK periods
          t <= t + 1'b1;
          if (t == $bits(t)'(4*HALF - 1)) begin t <= '0; st <= IDLE; end
        end

        default: st <= IDLE;
      endcase
    end
  end
endmodule
