`timescale 1ns/1ps
// ============================================================================
// Testbench for fault_monitor (sensor fusion cross-checks + fault policy).
//   1. healthy sensors                      -> no flags
//   2. injected roll disagreement 15 deg    -> flag only after N_SET samples,
//      30 samples (too short)               -> no flag
//   3. disagreement back to 3 deg           -> flag clears after N_CLR samples;
//      7 deg (between DIS_LO and DIS_HI)    -> flag stays (hysteresis)
//   4. |a| = 2 g (shaking)                  -> shake flag; disagreement then ignored
//   5. magnetometer: NACK, |m| too big      -> mag_fault
//   6. MPU NACK, and samples stop (stale)   -> imu_fault
//   7. noisy disagreement 7..13 deg         -> no spurious flag; 12..18 deg -> set once, no chatter
// Runs with a 1 MHz clock and STALE_MS = 50 so the stale test is short.
// ============================================================================
module tb_fault;
  localparam int CLK_HZ = 1_000_000;
  logic clk = 0, reset = 1;
  always #500 clk = ~clk;

  logic               sv = 0, av = 0, mpu_ok = 1, mag_ok = 1;
  logic signed [15:0] ax = 0, ay = 0, az = 14100, mx = 500, my = 2280, mz = -150;
  logic signed [31:0] roll = 0, pitch = 0, acc_roll = 0, acc_pitch = 0;
  logic               shake, acc_disagree, mag_fault, imu_fault;

  fault_monitor #(.CLK_HZ(CLK_HZ), .N_SET(40), .N_CLR(40)) dut (
    .clk, .reset, .sample_valid(sv), .att_valid(av), .ax, .ay, .az, .mx, .my, .mz,
    .mpu_ok, .mag_ok, .roll, .pitch, .acc_roll, .acc_pitch,
    .shake, .acc_disagree, .mag_fault, .imu_fault);

  int errors = 0, n_set_events = 0, n_clr_events = 0;
  logic prev_dis = 0;
  always @(posedge clk) begin
    if (acc_disagree && !prev_dis) n_set_events++;
    if (!acc_disagree && prev_dis) n_clr_events++;
    prev_dis <= acc_disagree;
  end

  // one IMU sample: sample_valid, then (as the filter does) att_valid 3 clocks later
  task automatic sample(input real d_roll_deg);
    acc_roll = 32'($rtoi(d_roll_deg * 65536.0));
    @(negedge clk); sv = 1; @(negedge clk); sv = 0;
    repeat (2) @(negedge clk); av = 1; @(negedge clk); av = 0;
    repeat (4) @(negedge clk);
  endtask
  task automatic expect_eq(input string what, input int got, input int exp);
    if (got != exp) begin $display("ERROR %-58s got %0d expected %0d", what, got, exp); errors++; end
    else $display("ok    %-58s %0d", what, got);
  endtask

  initial begin
    int first;
    $dumpfile("tb_fault.vcd");
    $dumpvars(0, tb_fault);
    repeat (3) @(posedge clk); reset = 0;

    $display("--- 1. healthy sensors (values measured on our board)");
    repeat (60) sample(0.5);
    expect_eq("flags {imu, shake, mag, disagree}", {imu_fault, shake, mag_fault, acc_disagree}, 0);

    $display("--- 2. injected disagreement of 15 deg");
    repeat (30) sample(15.0);
    expect_eq("30 samples (< N_SET = 40): no flag yet", acc_disagree, 0);
    repeat (5) sample(0.0);
    first = -1;
    for (int i = 1; i <= 60; i++) begin sample(15.0); if (acc_disagree && first < 0) first = i; end
    expect_eq("flag raised after exactly N_SET samples", first, 40);

    $display("--- 3. recovery with hysteresis");
    repeat (100) sample(7.0);
    expect_eq("7 deg (between DIS_LO 5 and DIS_HI 10): stays flagged", acc_disagree, 1);
    first = -1;
    for (int i = 1; i <= 60; i++) begin sample(3.0); if (!acc_disagree && first < 0) first = i; end
    expect_eq("3 deg: cleared after exactly N_CLR samples", first, 40);

    $display("--- 4. shaking (|a| = 2 g)");
    az = 16'sd28000;
    repeat (3) sample(30.0);
    expect_eq("shake flag", shake, 1);
    repeat (80) sample(30.0);
    expect_eq("disagreement ignored while shaking", acc_disagree, 0);
    az = 16'sd14100;
    repeat (3) sample(0.0);
    expect_eq("shake clears at 0.86 g", shake, 0);

    $display("--- 5. magnetometer");
    mag_ok = 0; repeat (2) sample(0.0);
    expect_eq("mag NACK -> mag_fault", mag_fault, 1);
    mag_ok = 1; repeat (2) sample(0.0);
    expect_eq("mag back -> mag_fault clears", mag_fault, 0);
    mx = 16'sd9000; repeat (2) sample(0.0);
    expect_eq("|m| = 9300 counts (magnet nearby) -> mag_fault", mag_fault, 1);
    mx = 16'sd500;  repeat (2) sample(0.0);
    expect_eq("|m| back to 2340 -> clears", mag_fault, 0);

    $display("--- 6. IMU");
    mpu_ok = 0; repeat (2) @(posedge clk);
    expect_eq("MPU NACK -> imu_fault", imu_fault, 1);
    mpu_ok = 1; sample(0.0);
    expect_eq("MPU back -> clears", imu_fault, 0);
    repeat (40_000) @(posedge clk);       // 40 ms without a sample
    expect_eq("40 ms without samples: not yet stale", imu_fault, 0);
    repeat (15_000) @(posedge clk);       // 55 ms
    expect_eq("55 ms without samples (> 50 ms): imu_fault", imu_fault, 1);
    sample(0.0);
    expect_eq("samples resume -> clears", imu_fault, 0);

    $display("--- 7. noisy disagreement around the threshold");
    n_set_events = 0; n_clr_events = 0;
    for (int i = 0; i < 2000; i++) sample(10.0 + ($urandom % 601) / 100.0 - 3.0);   // 7 .. 13 deg
    $display("      7..13 deg: flag raised %0d time(s), cleared %0d time(s) in 2000 noisy samples", n_set_events, n_clr_events);
    expect_eq("7..13 deg noise: no spurious flag (needs 40 in a row > 10)", n_set_events, 0);
    n_set_events = 0; n_clr_events = 0;
    for (int i = 0; i < 2000; i++) sample(15.0 + ($urandom % 601) / 100.0 - 3.0);   // 12 .. 18 deg
    $display("      12..18 deg: flag raised %0d time(s), cleared %0d time(s)", n_set_events, n_clr_events);
    expect_eq("12..18 deg noise: raised exactly once", n_set_events, 1);
    expect_eq("12..18 deg noise: never cleared (no chatter)", n_clr_events, 0);

    $display("--------------------------------------------");
    if (errors == 0) $display("PASS: fault_monitor (cross-checks + fault policy)");
    else             $display("FAIL: %0d error(s)", errors);
    $display("--------------------------------------------");
    $finish;
  end
endmodule
