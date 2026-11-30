// ============================================================================
// attitude_controller: PD controller for the two reaction wheels.
//
//   wheel A holds YAW  (rotation about the z axis, gyro z)
//   wheel B holds ROLL (rotation about the x axis, gyro x)
//
// For each wheel:
//     err = target - angle                      (wrapped to -180 .. +180 deg)
//     cmd = Kp * err  -  Kd * rate              (rate = how fast the angle changes)
//     cmd is limited to -4095 .. +4095 (full PWM)
//
//   P term: push back towards the target, harder when further away.
//   D term: brake when the cube is already moving, so it doesn't overshoot.
//
// Gains come from the board switches so you can tune without re-synthesising:
//   Kp = kp_sel * 16  PWM counts per degree      (kp_sel = 0..15)
//   Kd = kd_sel * 4   PWM counts per deg/s       (kd_sel = 0..15)
//
// A reaction wheel pushes the cube the OPPOSITE way to the wheel's spin-up,
// and motor wiring can be either way round, so each wheel has an `invert`.
// If the cube runs away from the target instead of returning: flip invert.
//
// Uses your fp_mult for the two multiplications.
// ============================================================================
module attitude_controller (
    input  logic               clk, reset,
    input  logic               update,                 // new attitude available (1-clock pulse)
    input  logic               enable_a, enable_b,
    input  logic               invert_a, invert_b,
    input  logic [3:0]         kp_sel, kd_sel,
    input  logic signed [31:0] yaw, roll,               // Q16.16 deg
    input  logic signed [31:0] target_yaw, target_roll, // Q16.16 deg
    input  logic signed [16:0] rate_z, rate_x,          // gyro counts, 131 = 1 deg/s
    output logic signed [12:0] cmd_a, cmd_b             // -4095 .. +4095
);
  localparam logic signed [31:0] DEG180 = 32'sd180 <<< 16;
  localparam logic signed [31:0] DEG360 = 32'sd360 <<< 16;
  localparam int CMD_MAX = 4095;

  function automatic logic signed [31:0] wrap180(input logic signed [31:0] a);
    if      (a >  DEG180) wrap180 = a - DEG360;
    else if (a < -DEG180) wrap180 = a + DEG360;
    else                  wrap180 = a;
  endfunction

  // gains
  logic [15:0] kp;          // integer, PWM counts per degree
  logic [15:0] kd_q16;      // PWM counts per gyro count, 16 fraction bits
  assign kp     = 16'(kp_sel) * 16'd16;
  assign kd_q16 = 16'(kd_sel) * 16'd2001;   // (kd_sel*4) / 131 * 65536

  // errors
  logic signed [31:0] err_a, err_b;
  assign err_a = wrap180(target_yaw  - yaw);
  assign err_b = wrap180(target_roll - roll);

  // P and D terms (each saturates to 16-bit)
  logic signed [15:0] p_a, p_b, d_a, d_b;
  logic [3:0] unused_ovf, unused_inx;

  fp_mult #(.A_IN_W(32), .A_IN_F(16), .A_IN_SIGN(1), .B_IN_W(16), .B_IN_F(0), .B_IN_SIGN(0),
            .Y_OUT_W(16), .Y_OUT_F(0), .Y_OUT_SIGN(1)) mul_p_a (
    .a_in(err_a), .b_in(kp), .y(p_a), .ovf(unused_ovf[0]), .inx(unused_inx[0]));
  fp_mult #(.A_IN_W(32), .A_IN_F(16), .A_IN_SIGN(1), .B_IN_W(16), .B_IN_F(0), .B_IN_SIGN(0),
            .Y_OUT_W(16), .Y_OUT_F(0), .Y_OUT_SIGN(1)) mul_p_b (
    .a_in(err_b), .b_in(kp), .y(p_b), .ovf(unused_ovf[1]), .inx(unused_inx[1]));
  fp_mult #(.A_IN_W(17), .A_IN_F(0), .A_IN_SIGN(1), .B_IN_W(16), .B_IN_F(16), .B_IN_SIGN(0),
            .Y_OUT_W(16), .Y_OUT_F(0), .Y_OUT_SIGN(1)) mul_d_a (
    .a_in(rate_z), .b_in(kd_q16), .y(d_a), .ovf(unused_ovf[2]), .inx(unused_inx[2]));
  fp_mult #(.A_IN_W(17), .A_IN_F(0), .A_IN_SIGN(1), .B_IN_W(16), .B_IN_F(16), .B_IN_SIGN(0),
            .Y_OUT_W(16), .Y_OUT_F(0), .Y_OUT_SIGN(1)) mul_d_b (
    .a_in(rate_x), .b_in(kd_q16), .y(d_b), .ovf(unused_ovf[3]), .inx(unused_inx[3]));

  // u = P - D, limited, optionally inverted
  function automatic logic signed [12:0] limit(input logic signed [17:0] u, input logic inv);
    logic signed [17:0] v;
    v = inv ? -u : u;
    if      (v >  CMD_MAX) limit = 13'sd4095;
    else if (v < -CMD_MAX) limit = -13'sd4095;
    else                   limit = 13'(v);
  endfunction

  always_ff @(posedge clk) begin
    if (reset) begin
      cmd_a <= '0;
      cmd_b <= '0;
    end else begin
      if (!enable_a)   cmd_a <= '0;
      else if (update) cmd_a <= limit(18'(p_a) - 18'(d_a), invert_a);
      if (!enable_b)   cmd_b <= '0;
      else if (update) cmd_b <= limit(18'(p_b) - 18'(d_b), invert_b);
    end
  end
endmodule
