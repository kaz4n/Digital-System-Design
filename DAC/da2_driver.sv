// ============================================================================
// da2_driver: serial driver for the Digilent Pmod DA2 (two TI DAC121S101,
// 12 bit, sharing SYNC and SCLK, one DIN line each).
//
// One transfer = 16 SCLK cycles while SYNC is low, MSB first:
//     bit 15..14  don't care (sent as 0)
//     bit 13..12  power-down mode, 00 = normal operation
//     bit 11..0   DAC code, 0..4095  ->  Vout = 3.3 V * code / 4096
// The DAC samples DIN on the FALLING edge of SCLK, so DIN changes while SCLK
// is high (on its rising edge) and is stable around every falling edge.
// SCLK idles high; SYNC falls while SCLK is high and rises again after the
// 16th falling edge, then stays high for at least 2 SCLK periods (the chip
// needs > 33 ns before the next frame).
//
// SCLK = CLK / (2 * HALF). With CLK = 25 MHz and HALF = 2 -> 6.25 MHz
// (DAC121S101 allows up to 30 MHz). One transfer takes 16 * 4 + 8 = 72 clocks
// = 2.9 us, so the driver could update at > 300 kHz; it is fed at 1 kHz.
//
// Inputs are signed 16-bit and are CLAMPED to 0..4095, so a bad command can
// never wrap around (e.g. -1 would otherwise become 4095 = full scale).
// Handshake: the sender holds value_* and raises in_valid; the values are
// taken on the clock where in_valid && in_ready.
// ============================================================================
module da2_driver #(
    parameter int HALF = 2                 // clocks per half SCLK period
) (
    input  logic               clk, reset,
    input  logic               in_valid,
    output logic               in_ready,
    input  logic signed [15:0] value_a, value_b,
    output logic               sync_n,     // Pmod DA2 pin 1
    output logic               dina,       // pin 2
    output logic               dinb,       // pin 3
    output logic               sclk,       // pin 4
    output logic [11:0]        code_a, code_b   // last codes sent (for telemetry/ILA)
);
  function automatic logic [11:0] clamp12(input logic signed [15:0] v);
    if (v < 0)          return 12'd0;
    else if (v > 4095)  return 12'd4095;
    else                return v[11:0];
  endfunction

  typedef enum logic [1:0] { IDLE, SHIFT, GAP } state_t;
  state_t      st;
  logic [15:0] sh_a, sh_b;
  logic [3:0]  nbit;                       // bits already sampled by the DAC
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
          sync_n <= 1'b0;                  // SCLK is high: start of frame
          nbit   <= '0;
          t      <= '0;
          st     <= SHIFT;
        end

        SHIFT: begin
          t <= t + 1'b1;
          if (t == $bits(t)'(HALF - 1)) sclk <= 1'b0;          // falling edge: DAC samples DIN
          if (t == $bits(t)'(2*HALF - 1)) begin                // rising edge: next bit
            sclk <= 1'b1;
            t    <= '0;
            nbit <= nbit + 1'b1;
            if (nbit == 4'd15) begin                           // 16 bits done
              sync_n <= 1'b1;
              st     <= GAP;
            end else begin
              sh_a <= {sh_a[14:0], 1'b0};
              sh_b <= {sh_b[14:0], 1'b0};
            end
          end
        end

        GAP: begin                                             // SYNC high >= 2 SCLK periods
          t <= t + 1'b1;
          if (t == $bits(t)'(4*HALF - 1)) begin t <= '0; st <= IDLE; end
        end

        default: st <= IDLE;
      endcase
    end
  end
endmodule
