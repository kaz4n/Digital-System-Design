// ============================================================================
// dac_source: chooses what the DAC outputs and maps it to a bounded 12-bit code.
// A new code is produced on every `tick` (DAC update rate, 1 kHz in the design).
//
//   sel 0 : roll angle   code = 2048 + roll_q7 * 182 / 1024
//                        (182/1024 = 0.1777 ~ 2048 / (90 deg * 128)),
//                        so -90 .. +90 deg -> 0 .. 4095, saturated beyond
//   sel 1 : light        code = filtered XADC light (already 0..4095)
//   sel 2 : wheel A      code = 2048 + cmd_a / 2   (-4095..4095 -> 0..4095)
//   sel 3 : test wave    1 Hz triangle, 0 -> 4095 -> 0 in steps of 8 per tick
//                        (512 ticks up + 512 down = 1.024 s at 1 kHz)
// Every path ends in sat12(), so the output is always within 0..4095.
// ============================================================================
module dac_source (
    input  logic               clk, reset,
    input  logic               tick,
    input  logic [1:0]         sel,
    input  logic signed [15:0] roll_q7,
    input  logic [11:0]        light,
    input  logic signed [12:0] cmd_a,
    output logic               out_valid,
    output logic [11:0]        code
);
  function automatic logic [11:0] sat12(input logic signed [24:0] v);
    if (v < 0)         return 12'd0;
    else if (v > 4095) return 12'd4095;
    else               return v[11:0];
  endfunction

  logic signed [24:0] roll_scaled, cmd_scaled;
  assign roll_scaled = 25'sd2048 + ((25'(roll_q7) * 25'sd182) >>> 10);
  assign cmd_scaled  = 25'sd2048 + (25'(cmd_a) >>> 1);

  logic [11:0] tri_val;
  logic        tri_up;

  always_ff @(posedge clk) begin
    if (reset) begin
      out_valid <= 1'b0; code <= 12'd2048; tri_val <= '0; tri_up <= 1'b1;
    end else begin
      out_valid <= tick;
      if (tick) begin
        // triangle generator (runs all the time so it is continuous when selected)
        if (tri_up) begin
          if (tri_val >= 12'd4087) begin tri_val <= 12'd4095; tri_up <= 1'b0; end
          else tri_val <= tri_val + 12'd8;
        end else begin
          if (tri_val <= 12'd8) begin tri_val <= 12'd0; tri_up <= 1'b1; end
          else tri_val <= tri_val - 12'd8;
        end
        case (sel)
          2'd0: code <= sat12(roll_scaled);
          2'd1: code <= light;
          2'd2: code <= sat12(cmd_scaled);
          2'd3: code <= tri_val;
        endcase
      end
    end
  end
endmodule
