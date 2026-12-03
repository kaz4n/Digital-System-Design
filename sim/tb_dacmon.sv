`timescale 1ns/1ps
// ============================================================================
// Testbench for dac_monitor (analog loop-back vs commanded code).
// The "analog" loop-back is modelled as code x 0.658 + noise, optionally
// delayed (RC lag), and then broken in different ways.
//   1. healthy, 1 Hz triangle with 10 ms lag and +-20 LSB noise -> never flagged
//   2. healthy, source switch (step 0 -> 4095) with 30 ms lag   -> never flagged
//   3. wire unplugged (loop-back reads 0)                        -> flagged after exactly 100 samples
//   4. wire back                                                 -> cleared after exactly 100 samples
//   5. PWM stuck high (loop-back at full scale)                  -> flagged
// ============================================================================
module tb_dacmon;
  logic clk = 0, reset = 1;
  always #5 clk = ~clk;
  logic        sv = 0, fault;
  logic [11:0] code = 0, meas = 0;
  dac_monitor dut (.clk, .reset, .sample_valid(sv), .code, .dac_meas(meas), .dac_fault(fault));

  int errors = 0, n_flags = 0;
  logic prev = 0;
  always @(posedge clk) begin if (fault && !prev) n_flags++; prev <= fault; end

  logic [11:0] hist [64];
  task automatic sample(input int c, input int lag, input int mode);   // mode 0 ok, 1 unplugged, 2 stuck high
    int m;
    for (int i = 63; i > 0; i--) hist[i] = hist[i-1];
    hist[0] = 12'(c);
    m = $rtoi(hist[lag] * 0.658) + int'($urandom % 41) - 20;
    if (mode == 1) m = int'($urandom % 8);
    if (mode == 2) m = 2690 + int'($urandom % 11);
    if (m < 0) m = 0;
    @(negedge clk); code = 12'(c); meas = 12'(m); sv = 1; @(negedge clk); sv = 0;
  endtask
  task automatic expect_eq(input string what, input int got, input int exp);
    if (got != exp) begin $display("ERROR %-52s got %0d expected %0d", what, got, exp); errors++; end
    else $display("ok    %-52s %0d", what, got);
  endtask

  initial begin
    int first;
    for (int i = 0; i < 64; i++) hist[i] = 0;
    repeat (3) @(posedge clk); reset = 0;

    for (int k = 0; k < 3000; k++) sample((k % 1024) < 512 ? (k % 512) * 8 : 4095 - (k % 512) * 8, 10, 0);
    expect_eq("1 Hz triangle, 10 ms lag, noise: flags raised", n_flags, 0);
    repeat (200) sample(0, 30, 0);
    repeat (300) sample(4095, 30, 0);
    expect_eq("step 0 -> 4095 with 30 ms lag: flags raised", n_flags, 0);

    first = -1;
    for (int k = 1; k <= 150; k++) begin sample(2048, 0, 1); if (fault && first < 0) first = k; end
    expect_eq("loop-back wire off: flagged after N samples", first, 100);
    first = -1;
    for (int k = 1; k <= 150; k++) begin sample(2048, 0, 0); if (!fault && first < 0) first = k; end
    expect_eq("wire back: cleared after N samples", first, 100);
    repeat (150) sample(500, 0, 2);
    expect_eq("PWM stuck high (code 500, node at full scale): flagged", fault, 1);

    $display("--------------------------------------------");
    if (errors == 0) $display("PASS: dac_monitor (analog loop-back vs commanded code)");
    else             $display("FAIL: %0d error(s)", errors);
    $display("--------------------------------------------");
    $finish;
  end
  initial begin $dumpfile("tb_dacmon.vcd"); $dumpvars(0, tb_dacmon); end
endmodule
