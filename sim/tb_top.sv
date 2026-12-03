`timescale 1ns/1ps
// ============================================================================
// Whole-system testbench for cubesat_core:
//   MPU6050 + QMC5883L models on the I2C bus  ->  FPGA design  ->  UART line,
//   and a receiver here that decodes the telemetry frames exactly like the
//   ESP32 firmware does.
//
// Scenario
//   1. cube tilted roll = 20 deg, heading 30 deg, gyro has a bias
//      -> frames arrive, checksum ok, angles ~ correct, sensors ok, light > 0
//   2. wheel B enabled, Kp = 64: cube is tilted to 25 deg
//      -> roll follows, wheel B command = Kp * (target - roll)  (negative)
//   3. BTNC pressed -> target becomes 25 deg -> command ~ 0
//
// Faster settings than the real board so the simulation is short:
// 1 MHz I2C, 1000 samples/s, 16-sample gyro calibration, 1 ms startup.
// ============================================================================
module tb_top;
  localparam int CLK_HZ   = 100_000_000;
  localparam int BAUD     = 115_200;
  localparam int BIT_CLKS = CLK_HZ / BAUD;
  localparam real D2R     = 0.017453292519943295;

  logic clk = 0, reset = 1;
  always #5 clk = ~clk;

  logic [15:0] sw = '0;
  logic        btn_set = 0, btn_recal = 0, btn_crc = 0;
  logic [15:0] led;
  logic        scl_low, sda_low, mpu_low, mag_low, uart_tx;
  wire         scl = ~scl_low;
  wire         sda = ~(sda_low | mpu_low | mag_low);

  cubesat_core #(.CLK_HZ(CLK_HZ), .BAUD(BAUD), .I2C_HZ(1_000_000), .SAMPLE_HZ(1000),
                 .TELEM_HZ(50), .STARTUP_MS(1), .MAG_TYPE(0), .CAL_LOG2(4),
                 .LIGHT_HZ(20000), .SUN_DWELL(10), .INJ_GYRO(26200)) dut (
    .clk, .reset, .sw, .btn_set_target(btn_set), .btn_recal(btn_recal), .btn_dac_sel(1'b0), .btn_inj_crc(btn_crc), .btn_inj_sync(1'b0), .led, .rgb(),
    .scl_low, .sda_low, .sda_in(sda), .vauxp3(1'b0), .vauxn3(1'b0), .vauxp10(1'b0), .vauxn10(1'b0),
    .dac_pwm(), .dac_led(), .da2_sync_n(), .da2_dina(), .da2_dinb(), .da2_sclk(), .lat_strobe(), .uart_tx,
    .seg(), .dp(), .an());

  i2c_slave_model #(.ADDR(7'h68)) mpu (.scl, .sda, .sda_low(mpu_low));
  i2c_slave_model #(.ADDR(7'h0D)) qmc (.scl, .sda, .sda_low(mag_low));

  // ---------------------------------------------------------------- sensor "physics"
  task automatic set_pose(input real roll_deg, input real heading_deg);
    logic [15:0] ax, ay, az, gx, gy, gz, mx, my;
    real r = roll_deg * D2R, h = heading_deg * D2R;
    ax = 16'sd0;
    ay = 16'($rtoi(16384.0 * $sin(r)));
    az = 16'($rtoi(16384.0 * $cos(r)));
    gx = 16'sd40; gy = -16'sd25; gz = 16'sd12;     // gyro bias, cube is still
    mx = 16'($rtoi( 3000.0 * $cos(h)));
    my = 16'($rtoi(-3000.0 * $sin(h)));
    {mpu.regs[8'h3B], mpu.regs[8'h3C]} = ax;
    {mpu.regs[8'h3D], mpu.regs[8'h3E]} = ay;
    {mpu.regs[8'h3F], mpu.regs[8'h40]} = az;
    {mpu.regs[8'h41], mpu.regs[8'h42]} = 16'hF830;
    {mpu.regs[8'h43], mpu.regs[8'h44]} = gx;
    {mpu.regs[8'h45], mpu.regs[8'h46]} = gy;
    {mpu.regs[8'h47], mpu.regs[8'h48]} = gz;
    {qmc.regs[1], qmc.regs[0]} = mx;               // QMC is little-endian
    {qmc.regs[3], qmc.regs[2]} = my;
    {qmc.regs[5], qmc.regs[4]} = 16'sd500;
  endtask

  // ---------------------------------------------------------------- UART receiver + frame parser
  logic signed [15:0] w [31];        // words of the last good frame
  int frames_ok = 0, frames_bad = 0;

  function automatic logic [7:0] crc8(input logic [7:0] c, input logic [7:0] d);
    c ^= d;
    for (int i = 0; i < 8; i++) c = c[7] ? ((c << 1) ^ 8'h07) : (c << 1);
    return c;
  endfunction

  initial begin : uart_rx
    logic [7:0] b, len, sum;
    logic [7:0] payload [64];
    int state = 0, idx = 0;
    wait (reset == 0);
    forever begin
      // receive one byte (8N1)
      @(negedge clk); while (uart_tx !== 1'b0) @(negedge clk);
      repeat (BIT_CLKS + BIT_CLKS / 2) @(negedge clk);
      for (int k = 0; k < 8; k++) begin b[k] = uart_tx; if (k < 7) repeat (BIT_CLKS) @(negedge clk); end
      repeat (BIT_CLKS) @(negedge clk);           // middle of stop bit
      // frame state machine (same as the ESP32 code)
      case (state)
        0: state = (b == 8'hAA) ? 1 : 0;
        1: state = (b == 8'h55) ? 2 : (b == 8'hAA ? 1 : 0);
        2: begin len = b; sum = crc8(8'h00, b); idx = 0; state = (b == 62) ? 3 : 0; end
        3: begin payload[idx] = b; sum = crc8(sum, b); idx++; if (idx == len) state = 4; end
        4: begin
             if (b == sum) begin
               for (int i = 0; i < 31; i++) w[i] = {payload[2*i+1], payload[2*i]};
               frames_ok++;
             end else frames_bad++;
             state = 0;
           end
      endcase
    end
  end

  // ---------------------------------------------------------------- checks
  int errors = 0;
  function automatic real q7(input logic signed [15:0] v); return $itor(v) / 128.0; endfunction
  task automatic check(input string what, input real got, input real expected, input real tol);
    real d = got - expected;
    if (d > tol || d < -tol) begin
      $display("ERROR %-44s got %9.3f expected %9.3f", what, got, expected); errors++;
    end else $display("ok    %-44s got %9.3f expected %9.3f", what, got, expected);
  endtask

  task automatic wait_frames(input int n);
    int start = frames_ok;
    while (frames_ok < start + n) @(posedge clk);
  endtask

  initial begin
    int fc;
    mpu.regs[8'h6B] = 8'h40;
    set_pose(20, 30);
    sw = 16'h0042;              // SW1 = enable wheel B, Kp select = 4 (64 per deg), Kd = 0
    repeat (10) @(posedge clk);
    reset = 0;

    $display("--- 1. telemetry, roll 20 deg, heading 30 deg");
    wait_frames(3);
    fc = w[22];
    wait_frames(1);
    check("frame counter increments", $itor(w[22] - fc), 1, 0);
    check("CRC errors", $itor(frames_bad), 0, 0);
    check("status: mpu_ok", $itor(w[21][0]), 1, 0);
    check("status: mag_ok", $itor(w[21][1]), 1, 0);
    check("status: calibration finished", $itor(w[21][2]), 0, 0);
    check("status: wheel B enabled", $itor(w[21][4]), 1, 0);
    check("raw az in frame", $itor(w[2]), $rtoi(16384.0 * $cos(20 * D2R)), 0);
    check("acc_roll", q7(w[14]), 20, 0.05);
    check("roll (fused)", q7(w[11]), 20, 0.1);
    check("pitch (fused)", q7(w[12]), 0, 0.1);
    check("mag_yaw", q7(w[16]), 30, 0.05);
    check("yaw (fused)", q7(w[13]), 30, 0.2);
    check("target_roll set at end of calibration", q7(w[17]), 20, 0.1);
    check("light (sim ramp) is non-zero", (w[10] > 0) ? 1 : 0, 1, 0);
    check("wheel B command ~ 0 at target", $itor(w[20]), 0, 10);
    check("status2: SUN (light above threshold)", $itor(w[28][2]), 1, 0);
    check("status2: no tilt alarm at roll 20 deg (needs > 20)", $itor(w[28][3]), 0, 0);
    check("status2: DAC source = 3 (triangle) after reset", $itor(w[28][1:0]), 3, 0);
    check("dac_meas = loopback stub value", $itor(w[25]), 1234, 0);
    check("light_raw (sim ramp) > 1000", (w[23] > 1000) ? 1 : 0, 1, 0);
    check("dac code within 0..4095", (w[24] >= 0 && w[24] <= 4095) ? 1 : 0, 1, 0);

    $display("--- 2. cube pushed to roll 25 deg, wheel B must push back");
    set_pose(25, 30);
    wait_frames(15);            // 300 ms: filter has settled
    check("roll follows to 25", q7(w[11]), 25, 0.2);
    check("wheel B cmd = 64 * (target - roll)", $itor(w[20]), 64.0 * (q7(w[17]) - q7(w[11])), 6);
    check("wheel B cmd is about -320", $itor(w[20]), -320, 15);
    check("wheel A off (SW0 = 0)", $itor(w[19]), 0, 0);
    check("tilt alarm: roll 25 deg > 20 deg", $itor(w[28][3]), 1, 0);

    $display("--- 3. press BTNC: hold the new attitude");
    btn_set = 1; repeat (100) @(posedge clk); btn_set = 0;
    wait_frames(2);
    check("target_roll now 25", q7(w[17]), 25, 0.2);
    check("wheel B command ~ 0", $itor(w[20]), 0, 15);

    $display("--- 4. BTND: inject a CRC error into one frame");
    begin
      int bad0 = frames_bad, ok0;
      btn_crc = 1; repeat (2_100_000) @(posedge clk); btn_crc = 0;   // > 20 ms debounce at 100 MHz
      ok0 = frames_ok;
      wait_frames(3);
      check("receiver rejected exactly one frame (CRC)", $itor(frames_bad - bad0), 1, 0);
      check("injection counter (CRC) = 1", $itor(w[30][7:0]), 1, 0);
    end

    $display("--- 5. SW12: inject a gyro bias -> fused roll disagrees with the accelerometer");
    check("no fault flags before injection", $itor(w[28][7:4]), 0, 0);
    sw[12] = 1;
    wait_frames(25);
    check("status2: injection active", $itor(w[28][8]), 1, 0);
    check("status2: ACC_DISAGREE flagged", $itor(w[28][4]), 1, 0);
    check("fused roll pulled away from acc roll (> 10 deg)", (q7(w[11]) - q7(w[14]) > 10.0) ? 1 : 0, 1, 0);
    check("policy: wheel B disabled", $itor(w[21][4]), 0, 0);
    check("policy: wheel B command 0", $itor(w[20]), 0, 0);
    sw[12] = 0;
    wait_frames(25);
    check("flag clears after the fault is removed", $itor(w[28][4]), 0, 0);
    check("wheel B enabled again", $itor(w[21][4]), 1, 0);

    $display("--- 6. MPU stops answering: frames must keep coming (fallback timer), IMU fault, wheels off");
    force mpu_low = 1'b0;                        // MPU never ACKs any more
    begin
      int f0 = frames_ok;
      #200ms;
      check("frames still arrive (8 per 200 ms at the 25 ms fallback)", (frames_ok - f0 >= 6) ? 1 : 0, 1, 0);
    end
    check("status: mpu_ok = 0", $itor(w[21][0]), 0, 0);
    check("status2: IMU_FAULT", $itor(w[28][7]), 1, 0);
    check("policy: wheel B disabled", $itor(w[21][4]), 0, 0);
    release mpu_low;

    $display("--------------------------------------------");
    if (errors == 0) $display("PASS: whole system (%0d frames ok)", frames_ok);
    else             $display("FAIL: %0d error(s)", errors);
    $display("--------------------------------------------");
    $finish;
  end

  initial begin
    #2s;
    $display("FAIL: TIMEOUT (frames ok %0d, bad %0d)", frames_ok, frames_bad);
    $finish;
  end
endmodule
