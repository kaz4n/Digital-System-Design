`timescale 1ns/1ps
// Testbench for attitude_controller (the ESP32 turns cmd_a/cmd_b into PWM).
module tb_motor;
  logic clk = 0, reset = 1;
  always #5 clk = ~clk;

  logic               update = 0, enable_a = 1, enable_b = 1, invert_a = 0, invert_b = 0;
  logic [3:0]         kp_sel = 4'd4, kd_sel = 4'd2;   // Kp = 64 /deg, Kd = 8 per deg/s
  logic signed [31:0] yaw, roll, target_yaw, target_roll;
  logic signed [16:0] rate_z, rate_x;
  logic signed [12:0] cmd_a, cmd_b;

  attitude_controller dut (.*);

  int errors = 0;
  task automatic check(input string what, input int got, input int expected, input int tol);
    if (got > expected + tol || got < expected - tol) begin
      $display("ERROR %-45s got %6d expected %6d", what, got, expected); errors++;
    end else $display("ok    %-45s got %6d expected %6d", what, got, expected);
  endtask

  function automatic logic signed [31:0] q16(input real d); return $rtoi(d * 65536.0); endfunction

  task automatic step(input real y, input real ty, input real r, input real tr, input real wz, input real wx);
    @(negedge clk);
    yaw = q16(y); target_yaw = q16(ty); roll = q16(r); target_roll = q16(tr);
    rate_z = 17'($rtoi(wz * 131.0)); rate_x = 17'($rtoi(wx * 131.0));
    update = 1; @(negedge clk); update = 0; @(negedge clk);
  endtask

  initial begin
    repeat (5) @(posedge clk); reset = 0;

    step(0, 10, 0, 0, 0, 0);
    check("P only: 10 deg error * 64", cmd_a, 640, 1);
    check("wheel B: no error", cmd_b, 0, 0);

    step(0, 10, 0, -5, 20, 0);
    check("P - D: 640 - 20 deg/s * 8", cmd_a, 480, 2);
    check("wheel B: -5 deg * 64", cmd_b, -320, 1);

    step(170, -170, 0, 0, 0, 0);
    check("wrap: target -170, yaw 170 -> err +20", cmd_a, 1280, 1);

    step(0, 100, 0, 0, 0, 0);
    check("saturation at +4095", cmd_a, 4095, 0);

    invert_a = 1;
    step(0, 10, 0, 0, 0, 0);
    check("invert_a flips the sign", cmd_a, -640, 1);
    invert_a = 0;

    enable_b = 0;
    step(0, 0, 0, 30, 0, 0);
    check("disabled wheel B outputs 0", cmd_b, 0, 0);

    step(0, -16, 0, 0, 0, 0);
    check("negative error -> negative cmd", cmd_a, -1024, 1);

    $display("--------------------------------------------");
    if (errors == 0) $display("PASS: attitude_controller");
    else             $display("FAIL: %0d error(s)", errors);
    $display("--------------------------------------------");
    $finish;
  end
  initial begin $dumpfile("tb_motor.vcd"); $dumpvars(0, tb_motor); end
endmodule
