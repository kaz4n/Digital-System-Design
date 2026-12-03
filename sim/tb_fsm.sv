`timescale 1ns/1ps
// ============================================================================
// Testbench for hysteresis_fsm (sun/eclipse + tilt alarm) and the
// moving_average -> hysteresis chain used on the XADC light path.
//
//   1. step up / step down           -> exactly 1 transition each, right sample
//   2. noise around T_HI and T_LO     -> exactly 1 transition (no chatter);
//                                        a plain single-threshold comparator
//                                        on the same data chatters (counted)
//   3. slow ramp up and down          -> 2 transitions, at 501 and 249
//   4. dwell time                     -> no switch back before DWELL samples
//   5. tilt alarm (Q9.7 deg)          -> ALARM above 20 deg, OK below 15 deg
//   6. noisy ramp through moving_average + FSM -> exactly 2 transitions
// ============================================================================
module tb_fsm;
  logic clk = 0, reset = 1;
  always #5 clk = ~clk;

  // sun/eclipse instance (thresholds as in cubesat_core) and a dwell instance
  logic        v = 0, st, ch, st_d, ch_d;
  logic [11:0] val = 0;
  hysteresis_fsm #(.W(12), .T_HI(500), .T_LO(250), .DWELL(0)) dut   (.clk, .reset, .in_valid(v), .value(val), .state(st),   .changed(ch));
  hysteresis_fsm #(.W(12), .T_HI(500), .T_LO(250), .DWELL(5)) dut_d (.clk, .reset, .in_valid(v), .value(val), .state(st_d), .changed(ch_d));

  // tilt alarm instance
  logic        tv = 0, tst;
  logic [15:0] tval = 0;
  hysteresis_fsm #(.W(16), .T_HI(20*128), .T_LO(15*128), .DWELL(0)) dut_t (.clk, .reset, .in_valid(tv), .value(tval), .state(tst), .changed());

  // moving average -> FSM chain
  logic        mv = 0, mo_v, cst, cch;
  logic [11:0] mval = 0, mo;
  moving_average #(.W(12), .LOG2_N(4)) ma (.clk, .reset, .in_valid(mv), .in(mval), .out_valid(mo_v), .out(mo));
  hysteresis_fsm #(.W(12), .T_HI(500), .T_LO(250), .DWELL(0)) dut_c (.clk, .reset, .in_valid(mo_v), .value(mo), .state(cst), .changed(cch));

  int n_ch = 0, n_ch_c = 0, errors = 0;
  always @(posedge clk) begin if (ch) n_ch++; if (cch) n_ch_c++; end

  // naive comparator (no hysteresis) for comparison
  logic naive = 0; int n_naive = 0;
  always @(posedge clk) if (v) begin
    if ((val > 500) != naive) begin naive <= (val > 500); n_naive++; end
  end

  task automatic sample(input int x);
    @(negedge clk); val = 12'(x); v = 1; @(negedge clk); v = 0;
  endtask
  task automatic settle();                 // let pulses be counted before reading counters
    repeat (3) @(posedge clk); #1;
  endtask
  task automatic expect_eq(input string what, input int got, input int exp);
    if (got != exp) begin $display("ERROR %-52s got %0d expected %0d", what, got, exp); errors++; end
    else $display("ok    %-52s %0d", what, got);
  endtask

  initial begin
    int c0, at;
    $dumpfile("tb_fsm.vcd");
    $dumpvars(0, tb_fsm);
    repeat (3) @(posedge clk); reset = 0;

    $display("--- 1. step");
    c0 = n_ch;
    repeat (5) sample(100);
    sample(900); @(posedge clk);
    expect_eq("state after step to 900 (1 = SUN)", st, 1);
    repeat (5) sample(900);
    sample(50); settle();
    expect_eq("state after step to 50 (0 = ECLIPSE)", st, 0);
    expect_eq("transitions for up + down step", n_ch - c0, 2);

    $display("--- 2. noise around the thresholds");
    c0 = n_ch; n_naive = 0; naive = 0;
    for (int k = 0; k < 2000; k++) sample(500 + int'($urandom % 201) - 100);   // 400 .. 600
    settle();
    expect_eq("transitions with noise 400..600 around T_HI", n_ch - c0, 1);
    $display("      (a single comparator at 500 toggled %0d times on the same data)", n_naive);
    if (n_naive < 50) begin $display("ERROR naive comparator should chatter"); errors++; end
    c0 = n_ch;
    for (int k = 0; k < 2000; k++) sample(250 + int'($urandom % 201) - 100);   // 150 .. 350
    settle();
    expect_eq("transitions with noise 150..350 around T_LO", n_ch - c0, 1);

    $display("--- 3. slow ramp 0 -> 1000 -> 0");
    c0 = n_ch; at = -1;
    for (int x = 0; x <= 1000; x++) begin sample(x); @(posedge clk); if (st && at < 0) at = x; end
    expect_eq("ramp up: switches to SUN at value", at, 501);
    at = -1;
    for (int x = 1000; x >= 0; x--) begin sample(x); @(posedge clk); if (!st && at < 0) at = x; end
    expect_eq("ramp down: switches to ECLIPSE at value", at, 249);
    settle();
    expect_eq("transitions for the whole ramp", n_ch - c0, 2);

    $display("--- 4. dwell time (DWELL = 5 samples)");
    repeat (10) sample(0);
    sample(900); @(posedge clk);
    expect_eq("dwell FSM: SUN after first sample above T_HI", st_d, 1);
    sample(0); @(posedge clk);
    expect_eq("dwell FSM: still SUN 1 sample later (dwell)", st_d, 1);
    repeat (3) sample(0); @(posedge clk);
    expect_eq("dwell FSM: still SUN after 4 samples", st_d, 1);
    sample(0); @(posedge clk);
    expect_eq("dwell FSM: still SUN after 5 samples (dwell = 5)", st_d, 1);
    sample(0); @(posedge clk);
    expect_eq("dwell FSM: ECLIPSE on the 6th sample", st_d, 0);

    $display("--- 5. tilt alarm (Q9.7 degrees)");
    for (int d = 0; d <= 25; d++) begin @(negedge clk); tval = 16'(d * 128); tv = 1; @(negedge clk); tv = 0; end
    expect_eq("tilt 25 deg -> ALARM", tst, 1);
    for (int d = 25; d >= 16; d--) begin @(negedge clk); tval = 16'(d * 128); tv = 1; @(negedge clk); tv = 0; end
    expect_eq("tilt back to 16 deg -> still ALARM (hysteresis)", tst, 1);
    @(negedge clk); tval = 16'(14 * 128); tv = 1; @(negedge clk); tv = 0; @(posedge clk);
    expect_eq("tilt 14 deg -> OK", tst, 0);

    $display("--- 6. noisy ramp through moving_average -> FSM");
    for (int k = 0; k <= 1000; k++) begin
      int x, y;
      x = (k <= 500) ? 2 * k : 2 * (1000 - k);              // 0 -> 1000 -> 0
      y = x + int'($urandom % 301) - 150;
      @(negedge clk); mval = 12'(y < 0 ? 0 : y); mv = 1; @(negedge clk); mv = 0;
    end
    repeat (40) begin @(negedge clk); mval = 0; mv = 1; @(negedge clk); mv = 0; end
    settle();
    expect_eq("transitions (noise +-150 on a 0..1000..0 ramp)", n_ch_c, 2);

    $display("--------------------------------------------");
    if (errors == 0) $display("PASS: hysteresis FSMs + moving average chain");
    else             $display("FAIL: %0d error(s)", errors);
    $display("--------------------------------------------");
    $finish;
  end
endmodule
