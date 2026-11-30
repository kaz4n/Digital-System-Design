// ============================================================================
// cordic_atan2: angle = atan2(y, x) in degrees, using only shifts and adds.
//
// CORDIC "vectoring" idea: rotate the vector (x, y) step by step until y = 0.
// In step i we rotate by +-atan(2^-i). Rotating by atan(2^-i) only needs:
//     x' = x -+ (y >>> i)
//     y' = y +- (x >>> i)
// (no multiplier!). Adding up all the small rotation angles gives the total
// angle. After the loop, x = K * sqrt(x^2 + y^2) with K = 1.6468 (CORDIC gain).
//
// One step per clock: ITER (=16) clocks per result. Accuracy ~0.002 deg.
//
//   start  : 1-clock pulse with x_in, y_in valid
//   done   : 1-clock pulse, angle and mag valid
//   angle  : Q16.16 degrees, -180 .. +180   (65536 = 1 degree)
//   mag    : K * |(x, y)|, same scale as the inputs
//
// Input range: |x|, |y| < 2^(W-3) so that the gain can't overflow.
// ============================================================================
module cordic_atan2 #(
    parameter int W    = 32,
    parameter int ITER = 16
) (
    input  logic                clk, reset,
    input  logic                start,
    input  logic signed [W-1:0] x_in, y_in,
    output logic                busy,
    output logic                done,
    output logic signed [31:0]  angle,
    output logic signed [W-1:0] mag
);

  // atan(2^-i) in degrees * 65536
  function automatic logic signed [31:0] atan_lut(input int i);
    case (i)
      0: atan_lut = 32'sd2949120;   // 45.000 deg
      1: atan_lut = 32'sd1740967;   // 26.565
      2: atan_lut = 32'sd919879;    // 14.036
      3: atan_lut = 32'sd466945;    //  7.125
      4: atan_lut = 32'sd234379;    //  3.576
      5: atan_lut = 32'sd117304;    //  1.790
      6: atan_lut = 32'sd58666;     //  0.895
      7: atan_lut = 32'sd29335;     //  0.448
      8: atan_lut = 32'sd14668;
      9: atan_lut = 32'sd7334;
      10: atan_lut = 32'sd3667;
      11: atan_lut = 32'sd1833;
      12: atan_lut = 32'sd917;
      13: atan_lut = 32'sd458;
      14: atan_lut = 32'sd229;
      15: atan_lut = 32'sd115;
      16: atan_lut = 32'sd57;
      17: atan_lut = 32'sd29;
      default: atan_lut = 32'sd0;
    endcase
  endfunction

  localparam logic signed [31:0] DEG180 = 32'sd180 <<< 16;

  logic signed [W-1:0] x, y;
  logic signed [31:0]  z;
  logic [4:0]          i;

  always_ff @(posedge clk) begin
    if (reset) begin
      x <= '0; y <= '0; z <= '0; i <= '0;
      busy <= 1'b0; done <= 1'b0;
    end else begin
      done <= 1'b0;

      if (start && !busy) begin
        // CORDIC only converges for angles within +-99 deg, so if the vector
        // points left (x < 0) first rotate it by 180 deg: (x, y) -> (-x, -y).
        if (x_in < 0) begin
          x <= -x_in;
          y <= -y_in;
          z <= (y_in >= 0) ? DEG180 : -DEG180;
        end else begin
          x <= x_in;
          y <= y_in;
          z <= '0;
        end
        i    <= '0;
        busy <= 1'b1;
      end else if (busy) begin
        if (y >= 0) begin          // vector above the x axis: rotate clockwise
          x <= x + (y >>> i);
          y <= y - (x >>> i);
          z <= z + atan_lut(i);
        end else begin             // below: rotate counter-clockwise
          x <= x - (y >>> i);
          y <= y + (x >>> i);
          z <= z - atan_lut(i);
        end
        i <= i + 1'b1;
        if (i == ITER - 1) begin
          busy <= 1'b0;
          done <= 1'b1;
        end
      end
    end
  end

  assign angle = z;
  assign mag   = x;

endmodule
