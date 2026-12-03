`timescale 1ns/1ps
// ============================================================================
// Testbench for light_sensor (XADC sample path + moving average).
// The analog input is modelled as 12-bit code streams, as the brief asks:
// an XADC model emits a conversion every 50 clocks, alternating VAUX3 (light,
// value = `ana`) and VAUX10 (loopback, constant 1234).
//
// After every sample_valid the stimulus moves `ana` to the next value of the
// stream, so the next sample must contain exactly that value.
// Checks for each stream (step, sine, ramp, noisy):
//   - light_raw equals the value that was applied           (raw path)
//   - light equals floor(sum of the last 16 raw / 16)       (bit-exact model)
//   - dac_meas = 1234 (channel separation)
// Plus: sample_valid is a 1-clock pulse every CLK_HZ / SAMPLE_HZ clocks,
// 1000 per simulated second; step settles in exactly 16 samples; noise
// variance drops by > 8x.
// ============================================================================
module tb_xadc;
  localparam int CLK_HZ = 1_000_000, SAMPLE_HZ = 1000, DIV = CLK_HZ / SAMPLE_HZ;
  logic clk = 0, reset = 1;
  always #500 clk = ~clk;                 // 1 MHz keeps the simulation short

  logic        conv_valid = 0, sample_valid, light_conv;
  logic [4:0]  conv_chan = 0;
  logic [11:0] conv_code = 0, light_raw, light, dac_meas;
  logic [11:0] ana = 0;                   // the "analog" light value

  light_sensor #(.CLK_HZ(CLK_HZ), .SAMPLE_HZ(SAMPLE_HZ), .MA_LOG2(4)) dut (
    .clk, .reset, .conv_valid, .conv_chan, .conv_code,
    .sample_valid, .light_raw, .light, .dac_meas, .light_conv);

  // ---------------------------------------------------------------- XADC model
  int div = 0; bit which = 0;
  always @(posedge clk) begin
    conv_valid <= 0;
    if (++div == 50) begin
      div <= 0; which <= ~which;
      conv_valid <= 1;
      conv_chan  <= which ? 5'd26 : 5'd19;
      conv_code  <= which ? 12'd1234 : ana;
    end
  end

  // ---------------------------------------------------------------- reference model + checks
  int errors = 0, n_samples = 0;
  logic [11:0] hist [16];
  logic [11:0] expected_raw = 0;
  longint last_t = -1;
  int sum;

  always @(posedge clk) if (!reset && sample_valid) begin
    // pulse spacing
    if (last_t >= 0 && $time - last_t != DIV * 1000) begin
      $display("ERROR sample_valid spacing %0t", $time - last_t); errors++;
    end
    last_t = $time;
    // raw value
    if (light_raw !== expected_raw) begin
      $display("ERROR sample %0d: light_raw %0d, expected %0d", n_samples, light_raw, expected_raw); errors++;
    end
    // bit-exact moving average model
    for (int i = 15; i > 0; i--) hist[i] = hist[i-1];
    hist[0] = light_raw;
    sum = 0; for (int i = 0; i < 16; i++) sum += hist[i];
    if (light !== 12'(sum / 16)) begin
      $display("ERROR sample %0d: light %0d, model %0d", n_samples, light, sum / 16); errors++;
    end
    if (dac_meas !== 12'd1234) begin $display("ERROR dac_meas %0d", dac_meas); errors++; end
    n_samples++;
  end
  always @(posedge clk) if (sample_valid) begin   // 1-clock pulse
    @(posedge clk); if (sample_valid) begin $display("ERROR sample_valid longer than 1 clock"); errors++; end
  end

  // apply a new analog value right after a sample: it must show up in the next one
  task automatic apply(input logic [11:0] v);
    @(posedge clk iff sample_valid);
    #1;                                   // after the checker has looked at this sample
    ana = v; expected_raw = v;
  endtask

  // ---------------------------------------------------------------- stimulus
  initial begin
    int first, settle;
    real mean_in, var_in, mean_out, var_out;
    real xs[$], ys[$];
    $dumpfile("tb_xadc.vcd");
    $dumpvars(0, tb_xadc);
    for (int i = 0; i < 16; i++) hist[i] = 0;
    repeat (5) @(posedge clk); reset = 0;

    $display("--- step 0 -> 3000");
    repeat (20) apply(0);
    apply(3000);
    settle = 0;                      // samples that already see the step but are not settled yet
    repeat (20) begin
      apply(3000);
      if (light_raw == 3000 && light != 3000) settle++;
    end
    if (settle != 15) begin $display("ERROR step settled after %0d samples, expected 16", settle + 1); errors++; end
    else $display("ok    step response reaches 3000 after exactly 16 samples (window = 16)");

    $display("--- sine 2048 +- 1500, period 200 samples");
    for (int k = 0; k < 400; k++) apply(12'($rtoi(2048.0 + 1500.0 * $sin(2.0 * 3.14159265 * k / 200.0))));
    $display("ok    400 sine samples checked bit-exact");

    $display("--- ramp 0 .. 4095, +8 per sample");
    for (int k = 0; k < 512; k++) apply(12'(k * 8));
    $display("ok    ramp checked bit-exact (lag of a 16-tap average = 7.5 samples)");

    $display("--- noisy: 2000 + uniform noise +-400");
    for (int k = 0; k < 600; k++) begin
      logic [11:0] v;
      v = 12'(2000 + int'($urandom % 801) - 400);
      apply(v);
      if (k >= 32) begin xs.push_back(light_raw); ys.push_back(light); end
    end
    mean_in = 0; mean_out = 0;
    foreach (xs[i]) begin mean_in += xs[i]; mean_out += ys[i]; end
    mean_in /= xs.size(); mean_out /= ys.size();
    var_in = 0; var_out = 0;
    foreach (xs[i]) begin var_in += (xs[i]-mean_in)**2; var_out += (ys[i]-mean_out)**2; end
    var_in /= xs.size(); var_out /= ys.size();
    $display("      noise variance in %0.1f, out %0.1f, reduction %0.1fx (ideal 16x)", var_in, var_out, var_in / var_out);
    if (var_in / var_out < 8.0) begin $display("ERROR noise reduction too small"); errors++; end
    else $display("ok    moving average reduces noise variance by > 8x");

    $display("--- sample rate");
    begin
      int n0;
      n0 = n_samples;
      repeat (CLK_HZ) @(posedge clk);   // 1 s of simulated time
      $display("      %0d samples in 1 s of simulated time", n_samples - n0);
      if (n_samples - n0 < 999 || n_samples - n0 > 1001) begin $display("ERROR sample rate"); errors++; end
      else $display("ok    sample rate = %0d Hz (>= 500 Hz required)", n_samples - n0);
    end

    $display("--------------------------------------------");
    if (errors == 0) $display("PASS: light_sensor / XADC path (%0d samples checked)", n_samples);
    else             $display("FAIL: %0d error(s)", errors);
    $display("--------------------------------------------");
    $finish;
  end
endmodule
