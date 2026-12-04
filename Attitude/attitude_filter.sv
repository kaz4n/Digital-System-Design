// complementary filter -> roll, pitch, yaw. runs once per sensor sample
// acc angles: roll = atan2(ay,az), pitch = atan2(-ax, sqrt(ay^2+az^2)), mag yaw = atan2(-my,mx)
// all three use the same cordic one after another
// gyro integrate: pred = angle + (gyro - bias)*dt
// blend: angle = pred + (acc_angle - pred)/2^K  (K=6 -> trust gyro 0.984, accel 0.016, just a shift no multiplier)
// gyro bias = average of 2^CAL_LOG2 samples after reset or recal, cube must stay still
// formats: angles Q16.16 deg, *_q7 is Q9.7 deg for telemetry, rate_* is gyro counts (131 = 1 deg/s)
// use fp_mult for gyro*dt and fixed_point_converter for Q16.16 -> Q9.7
module attitude_filter #(
    parameter int SAMPLE_HZ = 200,
    parameter int CAL_LOG2  = 8,     // 256 samples for gyro calibration
    parameter int K_ACC     = 6,     // roll/pitch blend 1/64
    parameter int K_MAG     = 7      // yaw blend 1/128 (mag is more noisy)
) (
    input  logic clk, reset,
    input  logic recal,                          // 1 clock pulse, redo gyro calibration

    input  logic               sample_valid,
    input  logic signed [15:0] ax, ay, az, gx, gy, gz, mx, my, mz,
    input  logic               mpu_ok, mag_ok,
    input  logic               acc_trust,        // 0 = shaking, gyro only

    output logic               out_valid,        // pulse after each update
    output logic               calibrating,
    output logic signed [31:0] roll, pitch, yaw,               // fused, Q16.16 deg
    output logic signed [31:0] acc_roll, acc_pitch, mag_yaw,   // sensor-only, Q16.16 deg
    output logic signed [16:0] rate_x, rate_y, rate_z,         // gyro - bias
    output logic signed [15:0] roll_q7, pitch_q7, yaw_q7,
    output logic signed [15:0] acc_roll_q7, acc_pitch_q7, mag_yaw_q7
);

  localparam logic signed [31:0] DEG180 = 32'sd180 <<< 16;
  localparam logic signed [31:0] DEG360 = 32'sd360 <<< 16;

  // degrees per gyro count per sample = 1/(131*SAMPLE_HZ) = 3.8e-5 at 200 Hz
  // we store it with 32 fraction bits (value*2^32), thats why B_IN_F = 32 in fp_mult
  localparam logic [63:0] K_DT = (64'd4294967296 + 64'(131 * SAMPLE_HZ / 2)) / 64'(131 * SAMPLE_HZ); // 163930 at 200 Hz
  // 1/cordic gain, Q0.16
  localparam logic [15:0] INV_K = 16'd39797;                             // 0.60725

  // keep the angle between -180 and +180
  function automatic logic signed [31:0] wrap180(input logic signed [31:0] a);
    if      (a >  DEG180) wrap180 = a - DEG360;
    else if (a < -DEG180) wrap180 = a + DEG360;
    else                  wrap180 = a;
  endfunction

  // cordic
  logic               c_start, c_busy, c_done;
  logic signed [31:0] c_x, c_y, c_angle, c_mag;

  cordic_atan2 u_cordic (
    .clk(clk), .reset(reset), .start(c_start), .x_in(c_x), .y_in(c_y),
    .busy(c_busy), .done(c_done), .angle(c_angle), .mag(c_mag)
  );

  // latched inputs
  logic signed [15:0] s_ax, s_ay, s_az, s_gx, s_gy, s_gz, s_mx, s_my;
  logic               s_mag_ok, s_acc_trust;

  // gyro bias
  logic signed [15:0]          bias_x, bias_y, bias_z;
  logic signed [CAL_LOG2+16:0] sum_x, sum_y, sum_z;
  logic [CAL_LOG2-1:0]         cal_count;

  assign rate_x = 17'(s_gx) - 17'(bias_x);
  assign rate_y = 17'(s_gy) - 17'(bias_y);
  assign rate_z = 17'(s_gz) - 17'(bias_z);

  // multipliers, angle increment for this sample = rate * K_DT (Q16.16 deg)
  logic signed [31:0] inc_x, inc_y, inc_z;
  logic               unused_ovf_x, unused_ovf_y, unused_ovf_z, unused_inx_x, unused_inx_y, unused_inx_z;

  fp_mult #(.A_IN_W(17), .A_IN_F(0),  .A_IN_SIGN(1),
            .B_IN_W(18), .B_IN_F(32), .B_IN_SIGN(0),
            .Y_OUT_W(32), .Y_OUT_F(16), .Y_OUT_SIGN(1)) mul_dt_x (
    .a_in(rate_x), .b_in(18'(K_DT)), .y(inc_x), .ovf(unused_ovf_x), .inx(unused_inx_x));
  fp_mult #(.A_IN_W(17), .A_IN_F(0),  .A_IN_SIGN(1),
            .B_IN_W(18), .B_IN_F(32), .B_IN_SIGN(0),
            .Y_OUT_W(32), .Y_OUT_F(16), .Y_OUT_SIGN(1)) mul_dt_y (
    .a_in(rate_y), .b_in(18'(K_DT)), .y(inc_y), .ovf(unused_ovf_y), .inx(unused_inx_y));
  fp_mult #(.A_IN_W(17), .A_IN_F(0),  .A_IN_SIGN(1),
            .B_IN_W(18), .B_IN_F(32), .B_IN_SIGN(0),
            .Y_OUT_W(32), .Y_OUT_F(16), .Y_OUT_SIGN(1)) mul_dt_z (
    .a_in(rate_z), .b_in(18'(K_DT)), .y(inc_z), .ovf(unused_ovf_z), .inx(unused_inx_z));

  // sqrt(ay^2+az^2) = cordic magnitude / K, we need it for pitch
  logic signed [31:0] mag_yz, mag_yz_true;
  logic               unused_ovf_k, unused_inx_k;
  fp_mult #(.A_IN_W(32), .A_IN_F(0),  .A_IN_SIGN(1),
            .B_IN_W(16), .B_IN_F(16), .B_IN_SIGN(0),
            .Y_OUT_W(32), .Y_OUT_F(0), .Y_OUT_SIGN(1)) mul_inv_k (
    .a_in(mag_yz), .b_in(INV_K), .y(mag_yz_true), .ovf(unused_ovf_k), .inx(unused_inx_k));

  // filter math
  logic signed [31:0] pred_r, pred_p, pred_y;
  logic signed [31:0] err_r, err_p, err_y;
  assign pred_r = wrap180(roll  + inc_x);
  assign pred_p = wrap180(pitch + inc_y);
  assign pred_y = wrap180(yaw   + inc_z);
  assign err_r  = wrap180(acc_roll  - pred_r);
  assign err_p  = wrap180(acc_pitch - pred_p);
  assign err_y  = wrap180(mag_yaw   - pred_y);

  // fsm
  typedef enum logic [2:0] { F_IDLE, F_ROLL, F_PITCH, F_YAW, F_UPDATE } fstate_t;
  fstate_t fs;
  logic    c_waiting;   // cordic started, wait for done

  always_comb begin
    c_start = 1'b0;
    c_x     = '0;
    c_y     = '0;
    case (fs)
      F_ROLL : begin c_x = 32'(s_az) <<< 12; c_y = 32'(s_ay) <<< 12; end
      F_PITCH: begin c_x = mag_yz_true;       c_y = -(32'(s_ax) <<< 12); end
      F_YAW  : begin c_x = 32'(s_mx) <<< 12;  c_y = -(32'(s_my) <<< 12); end
      default: ;
    endcase
    if ((fs == F_ROLL || fs == F_PITCH || fs == F_YAW) && !c_waiting) c_start = 1'b1;
  end

  always_ff @(posedge clk) begin
    if (reset) begin
      fs          <= F_IDLE;
      c_waiting   <= 1'b0;
      out_valid   <= 1'b0;
      calibrating <= 1'b1;
      cal_count   <= '0;
      sum_x <= '0; sum_y <= '0; sum_z <= '0;
      bias_x <= '0; bias_y <= '0; bias_z <= '0;
      roll <= '0; pitch <= '0; yaw <= '0;
      acc_roll <= '0; acc_pitch <= '0; mag_yaw <= '0;
      mag_yz <= '0;
      {s_ax, s_ay, s_az, s_gx, s_gy, s_gz, s_mx, s_my} <= '0;
      s_mag_ok <= 1'b0; s_acc_trust <= 1'b1;
    end else begin
      out_valid <= 1'b0;

      if (recal) begin
        calibrating <= 1'b1;
        cal_count   <= '0;
        sum_x <= '0; sum_y <= '0; sum_z <= '0;
      end

      if (c_start) c_waiting <= 1'b1;

      case (fs)
        F_IDLE: if (sample_valid && mpu_ok) begin
          s_ax <= ax; s_ay <= ay; s_az <= az;
          s_gx <= gx; s_gy <= gy; s_gz <= gz;
          s_mx <= mx; s_my <= my; s_mag_ok <= mag_ok; s_acc_trust <= acc_trust;
          fs <= F_ROLL;
        end

        F_ROLL: if (c_waiting && c_done) begin
          c_waiting <= 1'b0;
          acc_roll  <= c_angle;
          mag_yz    <= c_mag;              // K*sqrt(ay^2+az^2)
          fs        <= F_PITCH;
        end

        F_PITCH: if (c_waiting && c_done) begin
          c_waiting <= 1'b0;
          acc_pitch <= c_angle;
          fs        <= s_mag_ok ? F_YAW : F_UPDATE;
        end

        F_YAW: if (c_waiting && c_done) begin
          c_waiting <= 1'b0;
          mag_yaw   <= c_angle;
          fs        <= F_UPDATE;
        end

        F_UPDATE: begin
          if (calibrating) begin
            // gyro calibration, average of 2^CAL_LOG2 samples
            sum_x     <= sum_x + s_gx;
            sum_y     <= sum_y + s_gy;
            sum_z     <= sum_z + s_gz;
            cal_count <= cal_count + 1'b1;
            if (&cal_count) begin             // this is the last sample
              bias_x      <= 16'((sum_x + s_gx) >>> CAL_LOG2);
              bias_y      <= 16'((sum_y + s_gy) >>> CAL_LOG2);
              bias_z      <= 16'((sum_z + s_gz) >>> CAL_LOG2);
              calibrating <= 1'b0;
              // start from absolute angles
              roll  <= acc_roll;
              pitch <= acc_pitch;
              yaw   <= s_mag_ok ? mag_yaw : 32'sd0;
            end
          end else begin
            // complementary filter
            if (s_acc_trust) begin
              roll  <= wrap180(pred_r + (err_r >>> K_ACC));
              pitch <= wrap180(pred_p + (err_p >>> K_ACC));
            end else begin                    // shaking, |a| not 1 g so accel angle is wrong
              roll  <= pred_r;
              pitch <= pred_p;
            end
            if (s_mag_ok) yaw <= wrap180(pred_y + (err_y >>> K_MAG));
            else          yaw <= pred_y;      // no mag, gyro only (it will drift)
          end
          out_valid <= 1'b1;
          fs        <= F_IDLE;
        end

        default: fs <= F_IDLE;
      endcase
    end
  end

  // Q16.16 -> Q9.7
  logic [5:0] unused_c_ovf, unused_c_inx;
  fixed_point_converter #(.IN_W(32), .IN_F(16), .OUT_W(16), .OUT_F(7)) cv0 (.x(roll),      .y(roll_q7),      .ovf(unused_c_ovf[0]), .inx(unused_c_inx[0]));
  fixed_point_converter #(.IN_W(32), .IN_F(16), .OUT_W(16), .OUT_F(7)) cv1 (.x(pitch),     .y(pitch_q7),     .ovf(unused_c_ovf[1]), .inx(unused_c_inx[1]));
  fixed_point_converter #(.IN_W(32), .IN_F(16), .OUT_W(16), .OUT_F(7)) cv2 (.x(yaw),       .y(yaw_q7),       .ovf(unused_c_ovf[2]), .inx(unused_c_inx[2]));
  fixed_point_converter #(.IN_W(32), .IN_F(16), .OUT_W(16), .OUT_F(7)) cv3 (.x(acc_roll),  .y(acc_roll_q7),  .ovf(unused_c_ovf[3]), .inx(unused_c_inx[3]));
  fixed_point_converter #(.IN_W(32), .IN_F(16), .OUT_W(16), .OUT_F(7)) cv4 (.x(acc_pitch), .y(acc_pitch_q7), .ovf(unused_c_ovf[4]), .inx(unused_c_inx[4]));
  fixed_point_converter #(.IN_W(32), .IN_F(16), .OUT_W(16), .OUT_F(7)) cv5 (.x(mag_yaw),   .y(mag_yaw_q7),   .ovf(unused_c_ovf[5]), .inx(unused_c_inx[5]));

endmodule
