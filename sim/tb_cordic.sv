`timescale 1ns/1ps
// Testbench for cordic_atan2: compares against the real atan2 / sqrt.
module tb_cordic;
  logic clk = 0, reset = 1;
  always #5 clk = ~clk;

  logic               start = 0, busy, done;
  logic signed [31:0] x_in, y_in, angle, mag;

  cordic_atan2 dut (.clk, .reset, .start, .x_in, .y_in, .busy, .done, .angle, .mag);

  localparam real K   = 1.646760258;
  localparam real R2D = 57.29577951308232;

  int  errors = 0;
  real worst_angle = 0, worst_mag = 0;

  task automatic run_one(input int xi, input int yi);
    real exp_a, got_a, exp_m, got_m, ea, em;
    @(negedge clk);
    x_in = xi <<< 12;           // same scaling the attitude filter uses
    y_in = yi <<< 12;
    start = 1;
    @(negedge clk);
    start = 0;
    @(posedge done); @(negedge clk);
    exp_a = $atan2($itor(yi), $itor(xi)) * R2D;
    got_a = $itor(angle) / 65536.0;
    exp_m = K * $sqrt($itor(xi) * $itor(xi) + $itor(yi) * $itor(yi)) * 4096.0;
    got_m = $itor(mag);
    ea = got_a - exp_a; if (ea < 0) ea = -ea;
    if (ea > 359.0) ea = 360.0 - ea;              // +180 and -180 are the same angle
    em = (exp_m > 0) ? (got_m - exp_m) / exp_m : 0; if (em < 0) em = -em;
    if (ea > worst_angle) worst_angle = ea;
    if (em > worst_mag)   worst_mag   = em;
    if (ea > 0.01 || em > 0.001) begin
      errors++;
      if (errors < 10)
        $display("ERROR atan2(%0d, %0d): got %f deg (exp %f), mag %f (exp %f)", yi, xi, got_a, exp_a, got_m, exp_m);
    end
  endtask

  initial begin
    repeat (5) @(posedge clk);
    reset = 0;
    // corner cases: the four axes, the diagonals, tiny and full-scale values
    run_one( 16384, 0);      run_one(0, 16384);     run_one(-16384, 0);   run_one(0, -16384);
    run_one( 1000, 1000);    run_one(-1000, 1000);  run_one(-1000, -1000); run_one(1000, -1000);
    run_one(-16384, 1);      run_one(-16384, -1);   run_one(3, 4);         run_one(32767, -32768);
    run_one(-32768, -32768); run_one(1, 0);
    // random vectors
    for (int n = 0; n < 2000; n++) begin
      int xi, yi;
      xi = $random % 32768;
      yi = $random % 32768;
      if (xi == 0 && yi == 0) xi = 1;
      run_one(xi, yi);
    end
    $display("worst angle error %f deg, worst magnitude error %f %%", worst_angle, worst_mag * 100.0);
    $display("--------------------------------------------");
    if (errors == 0) $display("PASS: cordic_atan2");
    else             $display("FAIL: %0d error(s)", errors);
    $display("--------------------------------------------");
    $finish;
  end
endmodule
