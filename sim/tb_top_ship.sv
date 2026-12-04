`timescale 1ns/1ps
// whole system testbench with the settings we ship on the board (same parameters as top_cubesat):
// 25 MHz clock, UART 460800, I2C 390 kHz, IMU 500 Hz, telemetry 100 Hz, K_ACC 7 / K_MAG 8,
// QMC5883P magnetometer (MAG_TYPE 2, address 0x2C) mounted 90 deg to the MPU (MAG_ROT90), sensor board vertical (MOUNT_VERT)
// only the startup wait (1 ms) and the gyro calibration length (16 samples) are shorter so the run is short
// 1. cube flat, heading 30 deg: frames every 10 ms with good CRC, sensors ok, angles right after the axis remap
// 2. both wheels on, Kp = 16/deg: pitch 10 deg -> wheel A = 16*(target - pitch), wheel B ~ 0
// 3. roll 10 deg -> wheel B = 16*(target - roll), wheel A ~ 0 (the wheels level the cube, yaw is free)
module tb_top_ship;
  localparam int  CLK_HZ   = 25_000_000;
  localparam int  BAUD     = 460_800;
  localparam real BIT_NS   = 1.0e9 / BAUD;
  localparam real D2R      = 0.017453292519943295;

  logic clk = 0, reset = 1;
  always #20 clk = ~clk;                         // 25 MHz

  logic [15:0] sw = '0;
  logic        btn_set = 0;
  logic [15:0] led;
  logic        scl_low, sda_low, mpu_low, mag_low, uart_tx;
  wire         scl = ~scl_low;
  wire         sda = ~(sda_low | mpu_low | mag_low);

  cubesat_core #(.CLK_HZ(CLK_HZ), .MAG_TYPE(2), .MAG_ROT90(1'b1), .MOUNT_VERT(1'b1),
                 .I2C_HZ(390_000), .SAMPLE_HZ(500), .TELEM_HZ(100), .BAUD(BAUD),
                 .K_ACC(7), .K_MAG(8), .STARTUP_MS(1), .CAL_LOG2(4)) dut (
    .clk, .reset, .sw, .btn_set_target(btn_set), .btn_recal(1'b0), .btn_dac_sel(1'b0), .btn_inj_crc(1'b0), .btn_inj_sync(1'b0),
    .led, .rgb(), .scl_low, .sda_low, .sda_in(sda), .vauxp3(1'b0), .vauxn3(1'b0), .vauxp10(1'b0), .vauxn10(1'b0),
    .dac_pwm(), .dac_led(), .da2_sync_n(), .da2_dina(), .da2_dinb(), .da2_sclk(), .lat_strobe(), .uart_tx,
    .seg(), .dp(), .an());

  i2c_slave_model #(.ADDR(7'h68)) mpu (.scl, .sda, .sda_low(mpu_low));
  i2c_slave_model #(.ADDR(7'h2C)) qmc (.scl, .sda, .sda_low(mag_low));

  // pose in cube (body) axes -> sensor registers, inverse of the remap in cubesat_core
  // accel body = 1 g * (-sin p, cos p sin r, cos p cos r); sensor: ax_s = ax_b, ay_s = -az_b, az_s = ay_b
  // mag body (level) = (3000 cos h, -3000 sin h, -2000); sensor (MAG_ROT90 + MOUNT_VERT): mx_s = mz_b, my_s = mx_b, mz_s = my_b
  task automatic set_pose(input real roll_deg, input real pitch_deg, input real heading_deg);
    real r = roll_deg * D2R, p = pitch_deg * D2R, h = heading_deg * D2R;
    logic [15:0] axb, ayb, azb, mxb, myb, mzb;
    axb = 16'($rtoi(-16384.0 * $sin(p)));
    ayb = 16'($rtoi( 16384.0 * $cos(p) * $sin(r)));
    azb = 16'($rtoi( 16384.0 * $cos(p) * $cos(r)));
    mxb = 16'($rtoi( 3000.0 * $cos(h)));
    myb = 16'($rtoi(-3000.0 * $sin(h)));
    mzb = -16'sd2000;
    {mpu.regs[8'h3B], mpu.regs[8'h3C]} = axb;
    {mpu.regs[8'h3D], mpu.regs[8'h3E]} = -azb;
    {mpu.regs[8'h3F], mpu.regs[8'h40]} = ayb;
    {mpu.regs[8'h41], mpu.regs[8'h42]} = 16'h0A00;
    {mpu.regs[8'h43], mpu.regs[8'h44]} = 16'sd40;       // gyro bias, cube still
    {mpu.regs[8'h45], mpu.regs[8'h46]} = -16'sd25;
    {mpu.regs[8'h47], mpu.regs[8'h48]} = 16'sd12;
    {qmc.regs[2], qmc.regs[1]} = mzb;                    // QMC5883P: little endian from 0x01
    {qmc.regs[4], qmc.regs[3]} = mxb;
    {qmc.regs[6], qmc.regs[5]} = myb;
  endtask

  // UART receiver (460800 8N1, timed in ns) + frame parser like the ESP32
  function automatic logic [7:0] crc8(input logic [7:0] c, input logic [7:0] d);
    c ^= d;
    for (int i = 0; i < 8; i++) c = c[7] ? ((c << 1) ^ 8'h07) : (c << 1);
    return c;
  endfunction
  logic signed [15:0] w [31];
  int  frames_ok = 0, frames_bad = 0;
  real t_last = 0.0, dt_min = 1.0e12, dt_max = 0.0;
  initial begin : uart_rx
    logic [7:0] b, len, sum;
    logic [7:0] payload [64];
    int state = 0, idx = 0;
    wait (reset == 0);
    forever begin
      @(negedge uart_tx);
      #(BIT_NS * 1.5);
      for (int k = 0; k < 8; k++) begin b[k] = uart_tx; if (k < 7) #(BIT_NS); end
      #(BIT_NS);
      case (state)
        0: state = (b == 8'hAA) ? 1 : 0;
        1: state = (b == 8'h55) ? 2 : (b == 8'hAA ? 1 : 0);
        2: begin len = b; sum = crc8(8'h00, b); idx = 0; state = (b == 62) ? 3 : 0; end
        3: begin payload[idx] = b; sum = crc8(sum, b); idx++; if (idx == len) state = 4; end
        4: begin
             if (b == sum) begin
               for (int i = 0; i < 31; i++) w[i] = {payload[2*i+1], payload[2*i]};
               if (frames_ok > 5) begin
                 if ($realtime - t_last < dt_min) dt_min = $realtime - t_last;
                 if ($realtime - t_last > dt_max) dt_max = $realtime - t_last;
               end
               t_last = $realtime;
               frames_ok++;
             end else frames_bad++;
             state = 0;
           end
      endcase
    end
  end

  // Pair each normal telemetry latch with the most recent completed IMU read.
  // These timestamps share the simulated FPGA clock. USB delivery is outside this check.
  realtime sample_ns = 0.0, max_age_ns = 0.0;
  int latches_checked = 0;
  always @(posedge dut.sample_valid) sample_ns = $realtime;
  always @(posedge dut.lat_strobe) begin
    if (dut.mpu_ok && !dut.calibrating && sample_ns > 0.0) begin
      if ($realtime - sample_ns > max_age_ns) max_age_ns = $realtime - sample_ns;
      latches_checked++;
    end
  end

  int errors = 0;
  function automatic real q7(input logic signed [15:0] v); return $itor(v) / 128.0; endfunction
  task automatic check(input string what, input real got, input real expected, input real tol);
    real d = got - expected;
    if (d > tol || d < -tol) begin
      $display("ERROR %-48s got %9.3f expected %9.3f", what, got, expected); errors++;
    end else $display("ok    %-48s got %9.3f expected %9.3f", what, got, expected);
  endtask
  task automatic wait_frames(input int n);
    int start = frames_ok;
    while (frames_ok < start + n) @(posedge clk);
  endtask

  initial begin
    mpu.regs[8'h6B] = 8'h40;
    set_pose(0, 0, 30);
    sw = 16'h0013;               // SW0 + SW1 = both wheels, Kp select 1 (16 per deg), Kd 0
    repeat (10) @(posedge clk);
    reset = 0;

    $display("--- 1. shipped settings, cube flat, heading 30 deg");
    wait_frames(60);
    check("CRC errors", $itor(frames_bad), 0, 0);
    check("frame period min (ms), 100 Hz", dt_min / 1.0e6, 10.0, 0.1);
    check("frame period max (ms), 100 Hz", dt_max / 1.0e6, 10.0, 0.1);
    check("status: mpu_ok", $itor(w[21][0]), 1, 0);
    check("status: mag_ok (QMC5883P at 0x2C)", $itor(w[21][1]), 1, 0);
    check("status: calibration finished", $itor(w[21][2]), 0, 0);
    check("acc_roll (vertical mount remap)", q7(w[14]), 0, 0.1);
    check("acc_pitch", q7(w[15]), 0, 0.1);
    check("roll (fused)", q7(w[11]), 0, 0.2);
    check("pitch (fused)", q7(w[12]), 0, 0.2);
    check("mag_yaw (90 deg mag + vertical mount)", q7(w[16]), 30, 0.1);
    check("target_pitch = level reference", q7(w[18]), 0, 0.2);
    check("target_roll = level reference", q7(w[17]), 0, 0.2);

    $display("--- 2. pitch 10 deg: wheel A pushes back, wheel B quiet");
    set_pose(0, 10, 30);
    wait_frames(150);            // 1.5 s, filter time constant 0.26 s
    check("pitch follows to 10", q7(w[12]), 10, 0.2);
    check("roll stays 0", q7(w[11]), 0, 0.2);
    check("status: wheel A enabled", $itor(w[21][3]), 1, 0);
    check("wheel A cmd = 16 * (target_pitch - pitch)", $itor(w[19]), 16.0 * (q7(w[18]) - q7(w[12])), 3);
    check("wheel A cmd about -160", $itor(w[19]), -160, 5);
    check("wheel B cmd ~ 0", $itor(w[20]), 0, 5);

    $display("--- 3. roll 10 deg, pitch 0: wheel B pushes back, wheel A quiet");
    set_pose(10, 0, 30);
    wait_frames(150);
    check("roll follows to 10", q7(w[11]), 10, 0.2);
    check("pitch back to 0", q7(w[12]), 0, 0.2);
    check("wheel B cmd = 16 * (target_roll - roll)", $itor(w[20]), 16.0 * (q7(w[17]) - q7(w[11])), 3);
    check("wheel B cmd about -160", $itor(w[20]), -160, 5);
    check("wheel A cmd ~ 0", $itor(w[19]), 0, 5);
    check("CRC errors over the whole run", $itor(frames_bad), 0, 0);

    $display("IMU sample_valid to JA4: max %.3f us across %0d post-calibration latches",
             max_age_ns / 1000.0, latches_checked);
    check("post-calibration sample-to-latch coverage", latches_checked >= 300, 1, 0);
    check("frame uses an IMU sample less than one sample period old",
          max_age_ns > 0.0 && max_age_ns < 2.0e6, 1, 0);
    $display("--------------------------------------------");
    if (errors == 0) $display("PASS: whole system with the shipped settings (%0d frames ok)", frames_ok);
    else             $display("FAIL: %0d error(s)", errors);
    $display("--------------------------------------------");
    $finish;
  end
  initial begin
    #4s;
    $display("FAIL: board-rate integration timed out (%0d valid frames)", frames_ok);
    $finish;
  end
endmodule
