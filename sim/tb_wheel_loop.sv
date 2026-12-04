`timescale 1ns/1ps
// ============================================================================
// Closed-loop simulation of one reaction-wheel axis (roll, wheel B):
//   the real RTL attitude_controller  +  a physics model of cube, wheel and motor
//
// Plant (real numbers, integrated every controller update, dt = 2 ms):
//   duty   = firmware mapping of cmd_b (ESP32 dutyOf): |cmd| < 40 -> 0,
//            else 60 % ... 80 % (static-friction compensation), applied at the
//            100 Hz frame rate (zero-order hold of 10 ms)
//   motor  = geared DC motor as a speed source with lag:
//            d(w_m)/dt = (W_MAX * duty - w_m) / TAU_M      (TAU_C when the duty is 0: coasting)
//   cube   = conservation of angular momentum about the axis (cube free to turn):
//            J_b * w_b + J_w * w_m = const  ->  d(w_b)/dt = (J_w / J_b) * d(w_m)/dt
//            (wheel mounted so that a positive command turns the cube positive; on the board
//             the invert switch SW3 chooses this)
// Sensors back to the controller: roll in Q16.16 degrees, rate in gyro counts (131 per deg/s).
//
// Cases: Kp = 128 /deg (kp_sel 8) with Kd = 0, 8 and 16 per deg/s (kd_sel 0, 2, 4).
// Start: cube pushed to 20 deg, target 0 deg, everything at rest.
// Checks: every case ends within +-1.5 deg; the damped cases overshoot less than Kd = 0 and
// settle (stay within +-2 deg) no more than 0.2 s later. With the wheel acting as a speed source
// the loop is close to first order, so P alone already converges; D mainly cuts the overshoot
// caused by the motor lag.
// Writes wheel_loop_kd<k>.csv for tools/wheel_loop_plot.py.
// ============================================================================
module tb_wheel_loop;
  localparam real DT = 0.002, W_MAX = 21.0, TAU_M = 0.12, TAU_C = 0.30, JRATIO = 0.02;
  localparam real R2D = 57.29577951308232;
  logic clk = 0, reset = 1;
  always #500 clk = ~clk;                       // 1 MHz is enough for the controller

  logic               update = 0;
  logic [3:0]         kd_sel = 0;
  logic signed [31:0] roll_q = 0;
  logic signed [16:0] rate_x = 0;
  logic signed [12:0] cmd_a, cmd_b;
  attitude_controller dut (.clk, .reset, .update, .enable_a(1'b0), .enable_b(1'b1),
                           .invert_a(1'b0), .invert_b(1'b0), .kp_sel(4'd8), .kd_sel,
                           .yaw('0), .roll(roll_q), .target_yaw('0), .target_roll('0),
                           .rate_z('0), .rate_x, .cmd_a, .cmd_b);

  function automatic real duty_of(input int cmd);        // same mapping as the ESP32 firmware
    int m = cmd < 0 ? -cmd : cmd;
    real d;
    if (m > 4095) m = 4095;
    if (m < 40) return 0.0;
    d = (614.0 + (m - 40) * (818.0 - 614.0) / (4095.0 - 40.0)) / 1023.0;
    return cmd < 0 ? -d : d;
  endfunction

  int errors = 0;
  real overshoot [3], settle [3], final_err [3];

  task automatic run_case(input int idx, input int kd);
    real th = 20.0 / R2D, wb = 0.0, wm = 0.0, duty = 0.0, dwm, t;
    real peak_neg = 0.0;
    int  fd, last_out = -1;
    string fn;
    kd_sel = 4'(kd);
    reset = 1; repeat (3) @(posedge clk); reset = 0;
    fn = $sformatf("wheel_loop_kd%0d.csv", kd * 4);
    fd = $fopen(fn, "w");
    $fwrite(fd, "t_s,roll_deg,rate_dps,cmd,duty,wheel_rpm\n");
    settle[idx] = 0.0;
    for (int n = 0; n < 2500; n++) begin                  // 5 s
      t = n * DT;
      roll_q = 32'($rtoi(th * R2D * 65536.0));
      rate_x = 17'($rtoi(wb * R2D * 131.0));
      @(negedge clk); update = 1; @(negedge clk); update = 0;
      repeat (3) @(posedge clk);
      if (n % 5 == 0) duty = duty_of(int'(cmd_b));       // ESP32 sees a new frame every 10 ms
      dwm = (duty != 0.0) ? (W_MAX * duty - wm) / TAU_M : -wm / TAU_C;
      wm += dwm * DT;
      wb += JRATIO * dwm * DT;
      th += wb * DT;
      if (th * R2D < peak_neg) peak_neg = th * R2D;
      if ((th * R2D > 2.0 || th * R2D < -2.0)) settle[idx] = t + DT;
      $fwrite(fd, "%0.3f,%0.4f,%0.3f,%0d,%0.3f,%0.1f\n", t, th * R2D, wb * R2D, cmd_b, duty, wm * 60.0 / 6.2832);
    end
    $fclose(fd);
    overshoot[idx] = -peak_neg;
    final_err[idx] = th * R2D;
    $display("Kd = %2d per deg/s: overshoot %5.2f deg, settled (|roll| <= 2 deg) at %4.2f s, final roll %5.2f deg",
             kd * 4, overshoot[idx], settle[idx], final_err[idx]);
    if (final_err[idx] > 1.5 || final_err[idx] < -1.5) begin $display("ERROR final error too large"); errors++; end
  endtask

  initial begin
    run_case(0, 0);
    run_case(1, 2);
    run_case(2, 4);
    if (!(overshoot[1] < overshoot[0] && overshoot[2] < overshoot[0])) begin
      $display("ERROR damping did not reduce the overshoot"); errors++;
    end
    if (settle[1] > settle[0] + 0.2 || settle[2] > settle[0] + 0.2) begin
      $display("ERROR damping slows the settling by more than 0.2 s"); errors++;
    end
    $display("--------------------------------------------");
    if (errors == 0) $display("PASS: wheel loop (RTL PD controller + cube/wheel/motor model)");
    else             $display("FAIL: %0d error(s)", errors);
    $display("--------------------------------------------");
    $finish;
  end
endmodule
