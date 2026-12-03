`timescale 1ns/1ps
// ============================================================================
// Testbench for the DAC path:
//   da2_driver  (Pmod DA2 serial timing, clamping)
//   pwm_dac     (12-bit PWM, glitch-free update)
//   dac_source  (source mapping, triangle, bounds)
//
// da2_driver checks, on every frame, with a receiver that behaves like the
// DAC121S101 (shifts DIN on the FALLING edge of SCLK while SYNC is low):
//   - exactly 16 falling edges per SYNC-low window
//   - first 4 bits are 0 (normal mode), last 12 = expected (clamped) code
//   - DIN never changes in the clock before a falling SCLK edge (setup)
//   - SYNC falls while SCLK is high; SCLK period = 2 * HALF clocks
//   - SYNC high time between frames >= 2 SCLK periods
// Stimulus: step (0 -> 4095), ramp, out-of-range values (clamped), channel B
// independent of channel A.
// ============================================================================
module tb_dac;
  localparam int HALF = 2;
  logic clk = 0, reset = 1;
  always #20 clk = ~clk;                   // 25 MHz, as on the board

  // ---------------------------------------------------------------- da2_driver
  logic               in_valid = 0, in_ready, sync_n, dina, dinb, sclk;
  logic signed [15:0] va = 0, vb = 0;
  logic [11:0]        code_a, code_b;
  da2_driver #(.HALF(HALF)) dut (.clk, .reset, .in_valid, .in_ready, .value_a(va), .value_b(vb),
                                 .sync_n, .dina, .dinb, .sclk, .code_a, .code_b);

  int errors = 0;
  // DAC121S101 model: shift on falling SCLK while SYNC low, latch on SYNC rise
  logic [15:0] sr_a, sr_b, got_a, got_b;
  int          nfall = 0, frames = 0;
  always @(negedge sclk) if (!sync_n) begin sr_a = {sr_a[14:0], dina}; sr_b = {sr_b[14:0], dinb}; nfall++; end
  always @(negedge sync_n) begin nfall = 0; if (sclk !== 1'b1) begin $display("ERROR SYNC fell while SCLK low"); errors++; end end
  always @(posedge sync_n) if (!reset) begin
    got_a = sr_a; got_b = sr_b; frames++;
    if (nfall != 16) begin $display("ERROR %0d SCLK falling edges in a frame (expected 16)", nfall); errors++; end
  end

  // setup check: DIN must not change on the clock edge just before SCLK falls
  logic prev_dina, prev_sclk;
  always @(posedge clk) begin
    prev_dina <= dina; prev_sclk <= sclk;
  end
  always @(negedge sclk) if (!sync_n && dina !== prev_dina && prev_sclk) begin
    $display("ERROR DIN changed together with the falling SCLK edge"); errors++;
  end

  // SCLK period and SYNC gap measurement
  realtime t_rise_prev = 0, t_sync_rise = 0, min_gap = 1e9, sclk_period = 0;
  always @(posedge sclk) if (!sync_n) begin
    if (t_rise_prev > 0) sclk_period = $realtime - t_rise_prev;
    t_rise_prev = $realtime;
  end
  always @(posedge sync_n) if (!reset) t_sync_rise = $realtime;
  always @(negedge sync_n) begin
    if (t_sync_rise > 0 && $realtime - t_sync_rise < min_gap) min_gap = $realtime - t_sync_rise;
    t_rise_prev = 0;
  end

  function automatic logic [11:0] clamp(input int v);
    return (v < 0) ? 12'd0 : (v > 4095) ? 12'd4095 : 12'(v);
  endfunction

  task automatic send(input int a, input int b);
    @(negedge clk); while (!in_ready) @(negedge clk);
    va = 16'(a); vb = 16'(b); in_valid = 1;
    @(negedge clk); in_valid = 0;
    @(posedge sync_n); @(negedge clk);
    if (got_a[15:12] !== 4'b0000 || got_a[11:0] !== clamp(a) || got_b[11:0] !== clamp(b)) begin
      $display("ERROR sent (%0d, %0d): DAC got A=%h B=%h, expected %h %h", a, b, got_a, got_b, clamp(a), clamp(b)); errors++;
    end
  endtask

  // ---------------------------------------------------------------- pwm_dac
  logic        p_valid = 0, pwm, p_update;
  logic [11:0] p_code = 0;
  pwm_dac u_pwm (.clk, .reset, .in_valid(p_valid), .code(p_code), .pwm, .update(p_update));

  task automatic pwm_check(input int code);
    int high = 0, edges = 0; logic prev;
    @(negedge clk); p_code = 12'(code); p_valid = 1; @(negedge clk); p_valid = 0;
    @(posedge clk iff p_update);              // new duty loaded at the period boundary
    @(posedge clk);                           // registered output lags one clock
    prev = pwm;
    for (int i = 0; i < 4096; i++) begin
      @(posedge clk); #1;
      if (pwm) high++;
      if (pwm && !prev) edges++;
      prev = pwm;
    end
    if (high != code || edges > 1) begin
      $display("ERROR pwm code %0d: high %0d clocks of 4096, %0d rising edges", code, high, edges); errors++;
    end else $display("ok    pwm code %4d -> high %4d / 4096 clocks (%.3f V average)", code, high, 3.3 * high / 4096.0);
  endtask

  // ---------------------------------------------------------------- dac_source
  logic               s_tick = 0, s_valid;
  logic [1:0]         s_sel = 3;
  logic signed [15:0] s_roll = 0;
  logic [11:0]        s_light = 0, s_code;
  logic signed [12:0] s_cmd = 0;
  dac_source u_src (.clk, .reset, .tick(s_tick), .sel(s_sel), .roll_q7(s_roll), .light(s_light),
                    .cmd_a(s_cmd), .out_valid(s_valid), .code(s_code));
  task automatic tick_src();
    @(negedge clk); s_tick = 1; @(negedge clk); s_tick = 0; @(negedge clk);
  endtask
  task automatic src_expect(input string what, input int exp);
    tick_src();
    if (s_code != 12'(exp)) begin $display("ERROR %-34s code %0d expected %0d", what, s_code, exp); errors++; end
    else $display("ok    %-34s code %0d", what, s_code);
  endtask

  initial begin
    $dumpfile("tb_dac.vcd");
    $dumpvars(0, tb_dac);
    repeat (5) @(posedge clk); reset = 0;

    $display("--- Pmod DA2: step, ramp, clamping");
    send(0, 4095); send(4095, 0);                                  // step both ways
    for (int c = 0; c <= 4095; c += 273) send(c, 4095 - c);         // ramp
    send(-1, 5000); send(-32768, 32767); send(4096, 4095);          // out of range -> clamped
    send(12'hA5A, 12'h5A5);                                         // bit pattern
    $display("ok    %0d frames decoded by the DAC model", frames);
    $display("      SCLK period %0.0f ns (%0.2f MHz, max 30 MHz), SYNC high gap >= %0.0f ns (min 33 ns)",
             sclk_period, 1000.0 / sclk_period, min_gap);
    if (sclk_period != 2 * HALF * 40) begin $display("ERROR SCLK period"); errors++; end
    if (min_gap < 2 * sclk_period)    begin $display("ERROR SYNC gap too short"); errors++; end

    $display("--- PWM DAC");
    pwm_check(0); pwm_check(1); pwm_check(1024); pwm_check(2048); pwm_check(4095);

    $display("--- DAC source mapping");
    s_sel = 0;
    s_roll = 0;               src_expect("roll 0 deg -> mid scale", 2048);
    s_roll = 16'sd11520;      src_expect("roll +90 deg -> full scale", 4095);
    s_roll = -16'sd11520;     src_expect("roll -90 deg -> zero", 0);
    s_roll = 16'sd23040;      src_expect("roll +180 deg -> saturated 4095", 4095);
    s_roll = -16'sd23040;     src_expect("roll -180 deg -> saturated 0", 0);
    s_roll = 16'sd3840;       src_expect("roll +30 deg", 2048 + (3840 * 182 >>> 10));
    s_sel = 1; s_light = 12'd1234; src_expect("light passes through", 1234);
    s_sel = 2;
    s_cmd = 13'sd4095;        src_expect("wheel A +4095 -> 4095", 4095);
    s_cmd = -13'sd4095;       src_expect("wheel A -4095 -> 0", 0);
    s_cmd = 0;                src_expect("wheel A 0 -> 2048", 2048);
    s_sel = 3;
    begin
      int mn = 4095, mx = 0, prev, turns = 0, steps = 0; bit up = 1;
      tick_src(); prev = s_code;
      for (int i = 0; i < 2100; i++) begin
        tick_src();
        if (int'(s_code) < mn) mn = s_code;
        if (int'(s_code) > mx) mx = s_code;
        if (up && int'(s_code) < prev) begin up = 0; turns++; end
        else if (!up && int'(s_code) > prev) begin up = 1; turns++; end
        if (int'(s_code) - prev > 8 || prev - int'(s_code) > 8) begin $display("ERROR triangle step %0d", s_code - prev); errors++; end
        prev = s_code;
      end
      $display("      triangle: min %0d max %0d, %0d turning points in 2100 ticks (period 1024 ticks = 1.024 s at 1 kHz)", mn, mx, turns);
      if (mn != 0 || mx != 4095 || turns < 3 || turns > 5) begin $display("ERROR triangle shape"); errors++; end
      else $display("ok    triangle spans 0..4095 with steps <= 8");
    end

    $display("--------------------------------------------");
    if (errors == 0) $display("PASS: DAC path (DA2 timing + clamping, PWM, source mapping)");
    else             $display("FAIL: %0d error(s)", errors);
    $display("--------------------------------------------");
    $finish;
  end
endmodule
