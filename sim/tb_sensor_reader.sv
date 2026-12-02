`timescale 1ns/1ps
// ============================================================================
// Testbench for sensor_reader + i2c_master, using i2c_slave_model devices.
//
// Three separate I2C buses:
//   bus A: MPU6050 + QMC5883L   (reader with MAG_TYPE = 0)  -> everything OK
//   bus B: MPU6050 only          (MAG_TYPE = 1)             -> mag_ok must be 0
//   bus C: HMC5883L only         (MAG_TYPE = 1)             -> mpu_ok must be 0,
//                                                              HMC byte order checked
//   bus D: MPU6050 + QMC5883P   (MAG_TYPE = 2)             -> 0x2C, data at 0x01
// Checks: init registers were written, sensor values decoded correctly,
// ok-flags correct.
// ============================================================================
module tb_sensor_reader;

  localparam int CLK_HZ = 100_000_000;
  logic clk = 0, reset = 1;
  always #5 clk = ~clk;

  int errors = 0;
  task automatic check(input bit cond, input string msg);
    if (!cond) begin $display("ERROR: %s", msg); errors++; end
    else             $display("ok    %s", msg);
  endtask

  // ---------------------------------------------------------------- bus A
  logic a_scl_low, a_sda_low, a_mpu_low, a_mag_low;
  wire  a_scl = ~a_scl_low;                                   // pull-up when nobody pulls low
  wire  a_sda = ~(a_sda_low | a_mpu_low | a_mag_low);
  logic a_valid, a_mpu_ok, a_mag_ok;
  logic signed [15:0] a_ax, a_ay, a_az, a_gx, a_gy, a_gz, a_t, a_mx, a_my, a_mz;

  sensor_reader #(.CLK_HZ(CLK_HZ), .I2C_HZ(400_000), .SAMPLE_HZ(1000), .STARTUP_MS(1), .MAG_TYPE(0)) rd_a (
    .clk, .reset, .scl_low(a_scl_low), .sda_low(a_sda_low), .sda_in(a_sda),
    .sample_valid(a_valid), .ax(a_ax), .ay(a_ay), .az(a_az), .gx(a_gx), .gy(a_gy), .gz(a_gz),
    .temp(a_t), .mx(a_mx), .my(a_my), .mz(a_mz), .mpu_ok(a_mpu_ok), .mag_ok(a_mag_ok));
  i2c_slave_model #(.ADDR(7'h68)) mpu_a (.scl(a_scl), .sda(a_sda), .sda_low(a_mpu_low));
  i2c_slave_model #(.ADDR(7'h0D)) qmc_a (.scl(a_scl), .sda(a_sda), .sda_low(a_mag_low));

  // ---------------------------------------------------------------- bus B
  logic b_scl_low, b_sda_low, b_mpu_low;
  wire  b_scl = ~b_scl_low;
  wire  b_sda = ~(b_sda_low | b_mpu_low);
  logic b_valid, b_mpu_ok, b_mag_ok;
  logic signed [15:0] b_ax, b_ay, b_az, b_gx, b_gy, b_gz, b_t, b_mx, b_my, b_mz;

  sensor_reader #(.CLK_HZ(CLK_HZ), .I2C_HZ(400_000), .SAMPLE_HZ(1000), .STARTUP_MS(1), .MAG_TYPE(1)) rd_b (
    .clk, .reset, .scl_low(b_scl_low), .sda_low(b_sda_low), .sda_in(b_sda),
    .sample_valid(b_valid), .ax(b_ax), .ay(b_ay), .az(b_az), .gx(b_gx), .gy(b_gy), .gz(b_gz),
    .temp(b_t), .mx(b_mx), .my(b_my), .mz(b_mz), .mpu_ok(b_mpu_ok), .mag_ok(b_mag_ok));
  i2c_slave_model #(.ADDR(7'h68)) mpu_b (.scl(b_scl), .sda(b_sda), .sda_low(b_mpu_low));

  // ---------------------------------------------------------------- bus C
  logic c_scl_low, c_sda_low, c_mag_low;
  wire  c_scl = ~c_scl_low;
  wire  c_sda = ~(c_sda_low | c_mag_low);
  logic c_valid, c_mpu_ok, c_mag_ok;
  logic signed [15:0] c_ax, c_ay, c_az, c_gx, c_gy, c_gz, c_t, c_mx, c_my, c_mz;

  sensor_reader #(.CLK_HZ(CLK_HZ), .I2C_HZ(400_000), .SAMPLE_HZ(1000), .STARTUP_MS(1), .MAG_TYPE(1)) rd_c (
    .clk, .reset, .scl_low(c_scl_low), .sda_low(c_sda_low), .sda_in(c_sda),
    .sample_valid(c_valid), .ax(c_ax), .ay(c_ay), .az(c_az), .gx(c_gx), .gy(c_gy), .gz(c_gz),
    .temp(c_t), .mx(c_mx), .my(c_my), .mz(c_mz), .mpu_ok(c_mpu_ok), .mag_ok(c_mag_ok));
  i2c_slave_model #(.ADDR(7'h1E)) hmc_c (.scl(c_scl), .sda(c_sda), .sda_low(c_mag_low));

  // ---------------------------------------------------------------- bus D
  logic d_scl_low, d_sda_low, d_mpu_low, d_mag_low;
  wire  d_scl = ~d_scl_low;
  wire  d_sda = ~(d_sda_low | d_mpu_low | d_mag_low);
  logic d_valid, d_mpu_ok, d_mag_ok;
  logic signed [15:0] d_ax, d_ay, d_az, d_gx, d_gy, d_gz, d_t, d_mx, d_my, d_mz;

  sensor_reader #(.CLK_HZ(CLK_HZ), .I2C_HZ(400_000), .SAMPLE_HZ(1000), .STARTUP_MS(1), .MAG_TYPE(2)) rd_d (
    .clk, .reset, .scl_low(d_scl_low), .sda_low(d_sda_low), .sda_in(d_sda),
    .sample_valid(d_valid), .ax(d_ax), .ay(d_ay), .az(d_az), .gx(d_gx), .gy(d_gy), .gz(d_gz),
    .temp(d_t), .mx(d_mx), .my(d_my), .mz(d_mz), .mpu_ok(d_mpu_ok), .mag_ok(d_mag_ok));
  i2c_slave_model #(.ADDR(7'h68)) mpu_d (.scl(d_scl), .sda(d_sda), .sda_low(d_mpu_low));
  i2c_slave_model #(.ADDR(7'h2C)) qmcp_d (.scl(d_scl), .sda(d_sda), .sda_low(d_mag_low));

  // ---------------------------------------------------------------- stimulus

  initial begin
    $dumpfile("tb_sensor_reader.vcd");
    $dumpvars(0, tb_sensor_reader);
  end

  initial begin
    // MPU6050 register contents (big-endian), MPU starts asleep (0x6B = 0x40)
    mpu_a.regs[8'h6B] = 8'h40;  mpu_b.regs[8'h6B] = 8'h40;
    {mpu_a.regs[8'h3B], mpu_a.regs[8'h3C]} = 16'h1234;   // ax
    {mpu_a.regs[8'h3D], mpu_a.regs[8'h3E]} = 16'hFF00;   // ay = -256
    {mpu_a.regs[8'h3F], mpu_a.regs[8'h40]} = 16'h4000;   // az = 16384 (1 g)
    {mpu_a.regs[8'h41], mpu_a.regs[8'h42]} = 16'hF830;   // temp
    {mpu_a.regs[8'h43], mpu_a.regs[8'h44]} = 16'h0083;   // gx = 131 (1 deg/s)
    {mpu_a.regs[8'h45], mpu_a.regs[8'h46]} = 16'hFF7D;   // gy = -131
    {mpu_a.regs[8'h47], mpu_a.regs[8'h48]} = 16'h7FFF;   // gz
    for (int i = 8'h3B; i <= 8'h48; i++) mpu_b.regs[i] = mpu_a.regs[i];
    // QMC5883L: X,Y,Z little-endian at 0x00
    qmc_a.regs[0] = 8'h34; qmc_a.regs[1] = 8'h12;   // mx = 0x1234
    qmc_a.regs[2] = 8'hCE; qmc_a.regs[3] = 8'hFF;   // my = -50
    qmc_a.regs[4] = 8'h00; qmc_a.regs[5] = 8'h80;   // mz = -32768
    // HMC5883L: X,Z,Y big-endian at 0x03
    {hmc_c.regs[3], hmc_c.regs[4]} = 16'h0101;      // mx
    {hmc_c.regs[5], hmc_c.regs[6]} = 16'h0202;      // mz
    {hmc_c.regs[7], hmc_c.regs[8]} = 16'h0303;      // my

    // QMC5883P: X,Y,Z little-endian at 0x01
    qmcp_d.regs[1] = 8'h22; qmcp_d.regs[2] = 8'h11;   // mx = 0x1122
    qmcp_d.regs[3] = 8'h9C; qmcp_d.regs[4] = 8'hFF;   // my = -100
    qmcp_d.regs[5] = 8'h07; qmcp_d.regs[6] = 8'h00;   // mz = 7
    mpu_d.regs[8'h6B] = 8'h40;

    repeat (10) @(posedge clk);
    reset = 0;

    // wait for the 2nd sample from each reader
    fork
      begin repeat (2) @(posedge a_valid); end
      begin repeat (2) @(posedge b_valid); end
      begin repeat (2) @(posedge c_valid); end
      begin repeat (2) @(posedge d_valid); end
    join
    @(posedge clk);

    $display("--- bus A: MPU6050 + QMC5883L");
    check(mpu_a.regs[8'h6B] == 8'h00, "MPU PWR_MGMT_1 written to 0x00 (wake)");
    check(mpu_a.regs[8'h1A] == 8'h03, "MPU CONFIG written to 0x03 (DLPF)");
    check(qmc_a.regs[8'h0B] == 8'h01, "QMC reg 0x0B = 0x01");
    check(qmc_a.regs[8'h09] == 8'h1D, "QMC reg 0x09 = 0x1D (continuous)");
    check(a_mpu_ok && a_mag_ok, "mpu_ok and mag_ok are 1");
    check(a_ax == 16'sh1234 && a_ay == -16'sd256 && a_az == 16'sd16384, "accel x/y/z decoded");
    check(a_t == 16'shF830, "temperature decoded");
    check(a_gx == 16'sd131 && a_gy == -16'sd131 && a_gz == 16'sh7FFF, "gyro x/y/z decoded");
    check(a_mx == 16'sh1234 && a_my == -16'sd50 && a_mz == -16'sd32768, "QMC mag x/y/z decoded (little-endian)");

    $display("--- bus B: MPU6050 only");
    check(b_mpu_ok && !b_mag_ok, "mpu_ok = 1, mag_ok = 0 (no magnetometer)");
    check(b_ax == 16'sh1234 && b_gz == 16'sh7FFF, "MPU still read correctly");

    $display("--- bus C: HMC5883L only");
    check(!c_mpu_ok && c_mag_ok, "mpu_ok = 0, mag_ok = 1 (no MPU)");
    check(hmc_c.regs[8'h02] == 8'h00 && hmc_c.regs[8'h00] == 8'h18, "HMC init registers written");
    check(c_mx == 16'h0101 && c_mz == 16'h0202 && c_my == 16'h0303, "HMC mag decoded (X,Z,Y big-endian)");

    $display("--- bus D: MPU6050 + QMC5883P");
    check(d_mpu_ok && d_mag_ok, "mpu_ok and mag_ok are 1 (QMC5883P at 0x2C)");
    check(qmcp_d.regs[8'h0B] == 8'h08 && qmcp_d.regs[8'h0A] == 8'hCF, "QMC5883P init: 0x0B = 0x08, 0x0A = 0xCF");
    check(d_mx == 16'sh1122 && d_my == -16'sd100 && d_mz == 16'sd7, "QMC5883P mag x/y/z decoded (from 0x01)");

    $display("--------------------------------------------");
    if (errors == 0) $display("PASS: sensor_reader");
    else             $display("FAIL: %0d error(s)", errors);
    $display("--------------------------------------------");
    $finish;
  end

  initial begin
    #20ms;
    $display("FAIL: TIMEOUT (no sample_valid)");
    $finish;
  end
endmodule
