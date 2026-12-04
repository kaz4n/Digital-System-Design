`timescale 1ns/1ps
// testbench for attitude_filter, we give fake sensor samples directly (no I2C) and check the angles
// 1. calibration remove the constant gyro bias, angles start from accel angles
// 2. static tilt: roll/pitch same as accel and no drift
// 3. only gyro rotation (no mag): yaw integrate 90 deg/s right, also wrap past +180
// 4. mag pull the yaw to the magnetic heading
// 5. moving roll: fused roll follow 30 deg/s rotation
module tb_attitude;
  logic clk = 0, reset = 1;
  always #5 clk = ~clk;

  localparam int  SAMPLE_HZ = 200;
  localparam real D2R = 0.017453292519943295;

  logic               recal = 0, sample_valid = 0, mpu_ok = 1, mag_ok = 0;
  logic signed [15:0] ax, ay, az, gx, gy, gz, mx, my, mz;
  logic               out_valid, calibrating;
  logic signed [31:0] roll, pitch, yaw, acc_roll, acc_pitch, mag_yaw;
  logic signed [16:0] rate_x, rate_y, rate_z;
  logic signed [15:0] roll_q7, pitch_q7, yaw_q7, acc_roll_q7, acc_pitch_q7, mag_yaw_q7;

  logic acc_trust = 1'b1;
  attitude_filter #(.SAMPLE_HZ(SAMPLE_HZ)) dut (.*);

  // gyro bias the sensor "have" (filter must remove it)
  localparam int BX = 57, BY = -33, BZ = 21;

  int errors = 0;
  function automatic real deg(input logic signed [31:0] q16); return $itor(q16) / 65536.0; endfunction
  function automatic real absr(input real v); return v < 0 ? -v : v; endfunction
  function automatic real angdiff(input real a, input real b);
    real d = a - b;
    while (d > 180)  d -= 360;
    while (d < -180) d += 360;
    return d;
  endfunction

  task automatic check(input string what, input real got, input real expected, input real tol);
    if (absr(angdiff(got, expected)) > tol) begin
      $display("ERROR %-40s got %9.3f  expected %9.3f (tol %0.2f)", what, got, expected, tol);
      errors++;
    end else
      $display("ok    %-40s got %9.3f  expected %9.3f", what, got, expected);
  endtask

  // body orientation (deg) and rates (deg/s) -> sensor counts
  task automatic sample(input real r_deg, input real p_deg, input real y_deg,
                        input real wx, input real wy, input real wz);
    real r = r_deg * D2R, p = p_deg * D2R, h = y_deg * D2R;
    @(negedge clk);
    // gravity seen by accel for roll r, pitch p
    ax = 16'($rtoi(-16384.0 * $sin(p)));
    ay = 16'($rtoi( 16384.0 * $cos(p) * $sin(r)));
    az = 16'($rtoi( 16384.0 * $cos(p) * $cos(r)));
    gx = 16'($rtoi(wx * 131.0) + BX);
    gy = 16'($rtoi(wy * 131.0) + BY);
    gz = 16'($rtoi(wz * 131.0) + BZ);
    // horizontal earth field to "north", with heading h the body see it rotated by -h
    mx = 16'($rtoi( 2000.0 * $cos(h)));
    my = 16'($rtoi(-2000.0 * $sin(h)));
    mz = 16'sd0;
    sample_valid = 1;
    @(negedge clk);
    sample_valid = 0;
    @(posedge out_valid);
  endtask

  initial begin
    real r_now;
    repeat (5) @(posedge clk);
    reset = 0;

    // 1. calibration
    $display("--- 1. calibration (cube still at roll 30, pitch -10)");
    while (calibrating) sample(30, -10, 0, 0, 0, 0);
    check("bias removed: rate_x", $itor(rate_x), 0, 0.5);
    check("bias removed: rate_z", $itor(rate_z), 0, 0.5);
    check("start roll = accel roll", deg(roll), 30, 0.05);
    check("start pitch = accel pitch", deg(pitch), -10, 0.05);

    // 2. static, no drift
    $display("--- 2. static for 5 s");
    repeat (5 * SAMPLE_HZ) sample(30, -10, 0, 0, 0, 0);
    check("acc_roll (CORDIC)", deg(acc_roll), 30, 0.02);
    check("acc_pitch (CORDIC)", deg(acc_pitch), -10, 0.02);
    check("roll still 30", deg(roll), 30, 0.05);
    check("pitch still -10", deg(pitch), -10, 0.05);
    check("yaw no drift (no mag)", deg(yaw), 0, 0.05);
    check("roll_q7 telemetry (deg*128)", $itor(roll_q7) / 128.0, 30, 0.02);

    // 3. gyro yaw
    $display("--- 3. yaw rotation 90 deg/s, no magnetometer");
    repeat (1 * SAMPLE_HZ) sample(30, -10, 0, 0, 0, 90);
    check("yaw after 1 s", deg(yaw), 90, 0.5);
    repeat (2 * SAMPLE_HZ) sample(30, -10, 0, 0, 0, 90);
    check("yaw after 3 s (270 -> -90, wrapped)", deg(yaw), -90, 1.0);
    check("yaw_q7 telemetry", $itor(yaw_q7) / 128.0, deg(yaw), 0.01);

    // 4. magnetometer
    $display("--- 4. magnetometer at heading 45 deg");
    mag_ok = 1;
    repeat (1) sample(30, -10, 45, 0, 0, 0);
    check("mag_yaw (CORDIC)", deg(mag_yaw), 45, 0.05);
    repeat (8 * SAMPLE_HZ) sample(30, -10, 45, 0, 0, 0);
    check("fused yaw pulled to 45", deg(yaw), 45, 0.2);

    // 5. moving roll
    $display("--- 5. roll 30 -> -30 at 30 deg/s");
    r_now = 30;
    for (int n = 0; n < 2 * SAMPLE_HZ; n++) begin
      r_now = 30.0 - 30.0 * $itor(n + 1) / SAMPLE_HZ;
      sample(r_now, -10, 45, -30, 0, 0);
    end
    check("roll follows rotation", deg(roll), -30, 0.5);
    check("pitch unchanged", deg(pitch), -10, 0.5);

    $display("--------------------------------------------");
    if (errors == 0) $display("PASS: attitude_filter");
    else             $display("FAIL: %0d error(s)", errors);
    $display("--------------------------------------------");
    $finish;
  end
  initial begin $dumpfile("tb_attitude.vcd"); $dumpvars(0, tb_attitude); end
endmodule
