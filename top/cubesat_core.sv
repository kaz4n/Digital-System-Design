// ============================================================================
// cubesat_core: everything that runs on the FPGA, without the I/O pins.
// (top_cubesat.sv only adds the open-drain I2C pins; this split lets the
//  testbench simulate the whole design with I2C device models.)
//
//   sensor_reader ──► attitude_filter ──► attitude_controller (cmd_a, cmd_b)
//        │ (I2C)            │                       │
//   light_sensor (XADC)     │                       │
//        └──────────────────┴───────────────────────┴──► telemetry_framer
//                                     ──► uart_transmitter ──► ESP32
// The motors are wired to the ESP32: it reads cmd_a / cmd_b (words 19/20) and
// the enable bits from each telemetry frame and drives the H-bridge.
//
// Board controls:
//   SW[0]    enable wheel A (pitch)        SW[2]  invert wheel A direction
//   SW[1]    enable wheel B (roll)         SW[3]  invert wheel B direction
// The wheels level the cube: wheel A pushes pitch and wheel B pushes roll back to the
// reference attitude (the cube is flat on the table when calibration ends). Yaw is free.
//   SW[7:4]  Kp select (Kp = SW*16 per deg)
//   SW[11:8] Kd select (Kd = SW*4 per deg/s)
//   SW[15:13] what the 7-segment display shows (see Display/seven_seg_display.sv)
//   BTNC     reference = current orientation (use it with the cube flat)
//   BTNU     recalibrate the gyro (keep the cube still for ~1.3 s)
// The target is also set automatically when calibration finishes.
//
// Telemetry frame: 23 words, see docs/telemetry_frame.md
// ============================================================================
module cubesat_core #(
    parameter int CLK_HZ     = 100_000_000,
    parameter int BAUD       = 115_200,
    parameter int I2C_HZ     = 100_000,
    parameter int SAMPLE_HZ  = 200,
    parameter int TELEM_HZ   = 50,
    parameter int STARTUP_MS = 100,
    parameter int MAG_TYPE   = 0,      // 0 = QMC5883L, 1 = HMC5883L, 2 = QMC5883P
    parameter bit MAG_ROT90  = 0,      // 1 = magnetometer turned 90 deg vs the MPU (see below)
    parameter bit MOUNT_VERT = 0,      // 1 = sensor breadboard stands vertically in the cube (see below)
    parameter int CAL_LOG2   = 8,
    parameter int LIGHT_HZ   = 1000,   // XADC sample rate after decimation (sample_valid)
    parameter int DAC_HZ     = 1000,   // DAC update rate
    parameter int SUN_HI     = 500,    // ECLIPSE -> SUN above this light level
    parameter int SUN_LO     = 250,    // SUN -> ECLIPSE below this (room ~900+, covered ~60)
    parameter int SUN_DWELL  = 100,    // samples (100 ms) to stay in a state before switching
    parameter int INJ_GYRO   = 6550,   // SW12 fault injection: gyro x bias added (131 = 1 deg/s -> 50 deg/s)
    parameter int K_ACC      = 6,      // complementary filter: accel weight 1/2^K_ACC per sample
    parameter int K_MAG      = 7       // magnetometer weight 1/2^K_MAG per sample
) (
    input  logic        clk, reset,
    input  logic [15:0] sw,
    input  logic        btn_set_target, btn_recal,
    input  logic        btn_dac_sel,                // BTNR: cycle the DAC source
    input  logic        btn_inj_crc,                // BTND: corrupt one byte of the next frame (CRC test)
    input  logic        btn_inj_sync,               // BTNL: corrupt the sync bytes of the next frame
    output logic [15:0] led,
    output logic [5:0]  rgb,                        // {LED17 r,g,b, LED16 r,g,b}

    // I2C (open drain)
    output logic        scl_low, sda_low,
    input  logic        sda_in,

    // analog pins: VAUX3 = LDR, VAUX10 = DAC loopback (RC node)
    input  logic        vauxp3, vauxn3, vauxp10, vauxn10,

    // DAC outputs
    output logic        dac_pwm,                    // JB1: PWM DAC -> RC filter
    output logic        dac_led,                    // JB2: same PWM -> LED (brightness = DAC value)
    output logic        da2_sync_n, da2_dina, da2_dinb, da2_sclk,   // JC1..4: Pmod DA2

    // latency strobe: high for 100 us when a telemetry frame latches its data (JA4 -> ESP32 D2)
    output logic        lat_strobe,

    // UART to ESP32 (telemetry, including the wheel commands)
    output logic        uart_tx,

    // 8-digit 7-segment display (active low)
    output logic [6:0]  seg,
    output logic        dp,
    output logic [7:0]  an
);

  // ---------------------------------------------------------------- inputs
  // switches and buttons are asynchronous: 2 flip-flop synchroniser
  logic [15:0] sw_m, sw_s;
  logic [1:0]  btn_m, btn_s, btn_prev;
  always_ff @(posedge clk) begin
    sw_m  <= sw;                          sw_s  <= sw_m;
    btn_m <= {btn_recal, btn_set_target}; btn_s <= btn_m;
    btn_prev <= btn_s;
  end
  logic set_target_pulse, recal_pulse;    // rising edges (button bounce just repeats the same action)
  assign set_target_pulse = btn_s[0] && !btn_prev[0];
  assign recal_pulse      = btn_s[1] && !btn_prev[1];

  // ---------------------------------------------------------------- sensors
  logic               sample_valid, mpu_ok, mag_ok;
  logic signed [15:0] ax, ay, az, gx, gy, gz, temp, mx, my, mz;

  sensor_reader #(.CLK_HZ(CLK_HZ), .I2C_HZ(I2C_HZ), .SAMPLE_HZ(SAMPLE_HZ),
                  .STARTUP_MS(STARTUP_MS), .MAG_TYPE(MAG_TYPE)) u_sensors (
    .clk, .reset, .scl_low, .sda_low, .sda_in,
    .sample_valid, .ax, .ay, .az, .gx, .gy, .gz, .temp, .mx, .my, .mz, .mpu_ok, .mag_ok);

  // XADC: conversion stream -> 1 kHz samples, moving average (sample_valid handshake)
  logic        conv_valid, light_valid, light_conv;
  logic [4:0]  conv_chan;
  logic [11:0] conv_code, light, light_raw, dac_meas;
  xadc_reader u_xadc (.clk, .reset, .vauxp3, .vauxn3, .vauxp10, .vauxn10,
                      .conv_valid, .conv_chan, .conv_code);
  light_sensor #(.CLK_HZ(CLK_HZ), .SAMPLE_HZ(LIGHT_HZ)) u_light (
    .clk, .reset, .conv_valid, .conv_chan, .conv_code,
    .sample_valid(light_valid), .light_raw, .light, .dac_meas, .light_conv);

  // FSM 1: sun / eclipse with hysteresis on the filtered light (0 = ECLIPSE)
  logic sun;
  hysteresis_fsm #(.W(12), .T_HI(SUN_HI), .T_LO(SUN_LO), .DWELL(SUN_DWELL)) u_sun (
    .clk, .reset, .in_valid(light_valid), .value(light), .state(sun), .changed());

  // ---------------------------------------------------------------- attitude
  logic               att_valid, calibrating;
  logic signed [31:0] roll, pitch, yaw, acc_roll, acc_pitch, mag_yaw;
  logic signed [16:0] rate_x, rate_y, rate_z;
  logic signed [15:0] roll_q7, pitch_q7, yaw_q7, acc_roll_q7, acc_pitch_q7, mag_yaw_q7;

  // The filter needs the magnetometer axes to point the same way as the MPU's.
  // On our breadboard (seen from above, row 1 at the top) the MPU's X points
  // left and Y down, but the magnetometer's X points up and Y left:
  //   magnetometer Y = MPU X   ->  mx (MPU frame) =  my (raw)
  //   magnetometer X = -MPU Y  ->  my (MPU frame) = -mx (raw)
  // Telemetry keeps sending the raw values.
  logic signed [15:0] mx_m, my_m;                  // magnetometer in the MPU's axes
  assign mx_m = MAG_ROT90 ? my       : mx;
  assign my_m = MAG_ROT90 ? 16'(-mx) : my;

  // Sensor -> cube (body) axes. In the cube the breadboard stands vertically, so
  // gravity is on the sensor's -Y axis (measured: ay = -0.89 g at rest).
  // Body frame: X_b = X_s, Y_b = Z_s, Z_b = -Y_s (right-handed, Z_b = cube "up"),
  // so turning the cube on the table is yaw (wheel A) and tilting it is roll (wheel B).
  // MOUNT_VERT = 0 keeps the old flat-breadboard frame (used by tb_top).
  function automatic logic signed [15:0] neg16(input logic signed [15:0] v);
    return (v == -16'sd32768) ? 16'sd32767 : -v;    // no overflow on -(-32768)
  endfunction
  logic signed [15:0] ax_b, ay_b, az_b, gx_b, gy_b, gz_b, mx_body, my_body, mz_body;
  assign ax_b    = ax;
  assign ay_b    = MOUNT_VERT ? az           : ay;
  assign az_b    = MOUNT_VERT ? neg16(ay)    : az;
  assign gx_b    = gx;
  assign gy_b    = MOUNT_VERT ? gz           : gy;
  assign gz_b    = MOUNT_VERT ? neg16(gy)    : gz;
  assign mx_body = mx_m;
  assign my_body = MOUNT_VERT ? mz           : my_m;
  assign mz_body = MOUNT_VERT ? neg16(my_m)  : mz;

  // ---- sensor fault injection (SW12): a gyro bias jump on x, inside the FPGA.
  // The fused roll then drifts away from the accelerometer roll and the
  // fault monitor must flag the disagreement and switch the wheels off.
  logic               inject_fault;
  logic signed [16:0] gx_sum;
  logic signed [15:0] gx_used;
  assign inject_fault = sw_s[12];
  assign gx_sum  = 17'(gx_b) + (inject_fault ? 17'(INJ_GYRO) : 17'sd0);
  assign gx_used = (gx_sum > 17'sd32767) ? 16'sd32767 : (gx_sum < -17'sd32768) ? -16'sd32768 : 16'(gx_sum);

  logic shake, acc_disagree, mag_fault, imu_fault;

  attitude_filter #(.SAMPLE_HZ(SAMPLE_HZ), .CAL_LOG2(CAL_LOG2), .K_ACC(K_ACC), .K_MAG(K_MAG)) u_att (
    .clk, .reset, .recal(recal_pulse),
    .sample_valid, .ax(ax_b), .ay(ay_b), .az(az_b), .gx(gx_used), .gy(gy_b), .gz(gz_b),
    .mx(mx_body), .my(my_body), .mz(mz_body), .mpu_ok,
    .mag_ok(mag_ok && !mag_fault),              // magnetometer fault -> yaw from the gyro only
    .acc_trust(!shake),                         // shaking -> no accelerometer correction
    .out_valid(att_valid), .calibrating,
    .roll, .pitch, .yaw, .acc_roll, .acc_pitch, .mag_yaw, .rate_x, .rate_y, .rate_z,
    .roll_q7, .pitch_q7, .yaw_q7, .acc_roll_q7, .acc_pitch_q7, .mag_yaw_q7);

  // ---- sensor cross-checks (Attitude/fault_monitor.sv)
  // fault times stay 0.2 s whatever the sample rate
  fault_monitor #(.CLK_HZ(CLK_HZ), .N_SET(SAMPLE_HZ / 5), .N_CLR(SAMPLE_HZ / 5)) u_fault (
    .clk, .reset, .sample_valid, .att_valid, .ax(ax_b), .ay(ay_b), .az(az_b), .mx(mx_body), .my(my_body), .mz(mz_body),
    .mpu_ok, .mag_ok, .roll, .pitch, .acc_roll, .acc_pitch,
    .shake, .acc_disagree, .mag_fault, .imu_fault);

  // ---------------------------------------------------------------- target
  logic signed [31:0] target_pitch, target_roll;
  logic               cal_prev;
  always_ff @(posedge clk) begin
    if (reset) begin
      target_pitch <= '0; target_roll <= '0; cal_prev <= 1'b1;
    end else begin
      cal_prev <= calibrating;
      if (set_target_pulse || (cal_prev && !calibrating)) begin
        target_pitch <= pitch;
        target_roll <= roll;
      end
    end
  end

  // ---------------------------------------------------------------- control
  logic               run_ok, en_a, en_b;
  logic signed [12:0] cmd_a, cmd_b;
  // never spin the wheels on bad data: IMU fault, attitude disagreement, calibrating; ECLIPSE = low power
  assign run_ok = mpu_ok && !calibrating && sun && !imu_fault && !acc_disagree;
  assign en_a   = sw_s[0] && run_ok;
  assign en_b   = sw_s[1] && run_ok;

  attitude_controller u_ctrl (
    .clk, .reset, .update(att_valid),
    .enable_a(en_a), .enable_b(en_b), .invert_a(sw_s[2]), .invert_b(sw_s[3]),
    .kp_sel(sw_s[7:4]), .kd_sel(sw_s[11:8]),
    .yaw(pitch), .roll, .target_yaw(target_pitch), .target_roll, .rate_z(rate_y), .rate_x,   // channel A = pitch
    .cmd_a, .cmd_b);

  // FSM 2: tilt alarm, max(|roll|, |pitch|) in Q9.7 degrees: OK -> ALARM above 20, back below 15
  logic [15:0] tilt_abs, abs_roll, abs_pitch;
  logic        tilt_alarm;
  assign abs_roll  = roll_q7[15]  ? 16'(-roll_q7)  : roll_q7;     // |angle| fits: max 180 deg = 23040
  assign abs_pitch = pitch_q7[15] ? 16'(-pitch_q7) : pitch_q7;
  always_ff @(posedge clk) tilt_abs <= reset ? '0 : (abs_roll > abs_pitch ? abs_roll : abs_pitch);
  logic att_valid_d;
  always_ff @(posedge clk) att_valid_d <= reset ? 1'b0 : att_valid;
  hysteresis_fsm #(.W(16), .T_HI(20*128), .T_LO(15*128), .DWELL(0)) u_tilt (
    .clk, .reset, .in_valid(att_valid_d), .value(tilt_abs), .state(tilt_alarm), .changed());

  // ---------------------------------------------------------------- DAC
  // BTNR cycles the source: 0 roll, 1 light, 2 wheel A command, 3 1 Hz triangle
  logic       dac_sel_press;
  logic [1:0] dac_sel;
  debounce #(.CLK_HZ(CLK_HZ)) u_db_dac (.clk, .reset, .in(btn_dac_sel), .out(), .rise(dac_sel_press));
  always_ff @(posedge clk) dac_sel <= reset ? 2'd3 : dac_sel + 2'(dac_sel_press);

  localparam int DAC_DIV = CLK_HZ / DAC_HZ;
  logic [$clog2(DAC_DIV)-1:0] dac_t;
  logic                       dac_tick;
  always_ff @(posedge clk) begin
    dac_tick <= reset ? 1'b0 : (dac_t == $bits(dac_t)'(DAC_DIV - 1));
    dac_t    <= (reset || dac_t == $bits(dac_t)'(DAC_DIV - 1)) ? '0 : dac_t + 1'b1;
  end

  logic        dac_valid, dac_update, da2_ready;
  logic [11:0] dac_code;
  dac_source u_dac_src (.clk, .reset, .tick(dac_tick), .sel(dac_sel),
                        .roll_q7, .light, .cmd_a, .out_valid(dac_valid), .code(dac_code));
  pwm_dac u_pwm (.clk, .reset, .in_valid(dac_valid), .code(dac_code), .pwm(dac_pwm), .update(dac_update));
  assign dac_led = dac_pwm;
  // Pmod DA2 gets the same code on channel A and the inverse on channel B
  // (not plugged in on our board, but the SPI lines are live for the ILA / a scope)
  da2_driver u_da2 (.clk, .reset, .in_valid(dac_valid), .in_ready(da2_ready),
                    .value_a(16'(dac_code)), .value_b(16'(12'd4095 - dac_code)),
                    .sync_n(da2_sync_n), .dina(da2_dina), .dinb(da2_dinb), .sclk(da2_sclk),
                    .code_a(), .code_b());

  // analog-vs-digital cross-check: XADC loop-back must follow the commanded DAC code
  logic dac_fault;
  dac_monitor u_dacmon (.clk, .reset, .sample_valid(light_valid), .code(dac_code), .dac_meas, .dac_fault);

  // ---------------------------------------------------------------- rate counters (per second)
  logic [15:0] xadc_rate, xadc_conv_rate, dac_rate;
  rate_counter #(.CLK_HZ(CLK_HZ)) u_rate_xadc (.clk, .reset, .pulse(light_valid), .rate(xadc_rate));
  rate_counter #(.CLK_HZ(CLK_HZ)) u_rate_conv (.clk, .reset, .pulse(light_conv),  .rate(xadc_conv_rate));
  rate_counter #(.CLK_HZ(CLK_HZ)) u_rate_dac  (.clk, .reset, .pulse(dac_update),  .rate(dac_rate));


  // ---------------------------------------------------------------- telemetry
  localparam int N_WORDS   = 31;
  localparam int TELEM_DIV         = CLK_HZ / TELEM_HZ;
  localparam int TELEM_FALLBACK    = TELEM_DIV * 5 / 4;       // 1.25 frame periods: only used when the IMU is silent
  localparam int SAMPLES_PER_FRAME = SAMPLE_HZ / TELEM_HZ;    // 5 IMU samples per frame at 500 Hz / 100 Hz

  logic [$clog2(TELEM_FALLBACK)-1:0] telem_cnt;
  logic [$clog2(SAMPLES_PER_FRAME+1)-1:0] att_cnt;
  logic                         telem_tick;
  logic [15:0]                  frame_count;
  always_ff @(posedge clk) begin
    if (reset) begin
      telem_cnt <= '0; telem_tick <= 1'b0; frame_count <= '0; att_cnt <= '0;
    end else begin
      // A frame starts right after every SAMPLES_PER_FRAME-th filter update, so the IMU
      // data in it is fresh (microseconds old) and the latency strobe marks the sample.
      // If the IMU stops (fault), a timer keeps frames coming every 25 ms.
      telem_tick <= 1'b0;
      if (att_valid) att_cnt <= (att_cnt == SAMPLES_PER_FRAME - 1) ? '0 : att_cnt + 1'b1;
      if ((att_valid && att_cnt == SAMPLES_PER_FRAME - 1) || telem_cnt == TELEM_FALLBACK - 1) begin
        telem_tick <= 1'b1;
        telem_cnt  <= '0;
      end else telem_cnt <= telem_cnt + 1'b1;
      if (telem_tick) frame_count <= frame_count + 1'b1;
    end
  end

  logic signed [15:0] target_roll_q7, target_pitch_q7;
  logic [1:0]         unused_ovf, unused_inx;
  fixed_point_converter #(.IN_W(32), .IN_F(16), .OUT_W(16), .OUT_F(7)) cv_tr (
    .x(target_roll), .y(target_roll_q7), .ovf(unused_ovf[0]), .inx(unused_inx[0]));
  fixed_point_converter #(.IN_W(32), .IN_F(16), .OUT_W(16), .OUT_F(7)) cv_ty (
    .x(target_pitch), .y(target_pitch_q7),  .ovf(unused_ovf[1]), .inx(unused_inx[1]));

  logic [15:0] status, status2;
  assign status2 = {6'd0, dac_fault, inject_fault, imu_fault, shake, mag_fault, acc_disagree, tilt_alarm, sun, dac_sel};
  assign status = {sw_s[11:8], sw_s[7:4], 1'b0, sw_s[3], sw_s[2], en_b, en_a, calibrating, mag_ok, mpu_ok};

  // word i lives in bits [16*i +: 16]  (keep in sync with docs/telemetry_frame.md)
  logic [N_WORDS*16-1:0] words;
  assign words = {
    inj_count,                   // 30  injected faults: [7:0] CRC, [15:8] sync
    xadc_conv_rate,              // 29  VAUX3 conversions per second
    status2,                     // 28
    dac_rate,                    // 27  DAC updates per second
    xadc_rate,                   // 26  light samples (sample_valid) per second
    {4'd0, dac_meas},            // 25  loopback: VAUX10 code of the RC node
    {4'd0, dac_code},            // 24  DAC code being output
    {4'd0, light_raw},           // 23  unfiltered light sample
    frame_count,                 // 22
    status,                      // 21
    16'(cmd_b), 16'(cmd_a),      // 20, 19
    target_pitch_q7,             // 18
    target_roll_q7,              // 17
    mag_yaw_q7,                  // 16
    acc_pitch_q7,                // 15
    acc_roll_q7,                 // 14
    yaw_q7,                      // 13
    pitch_q7,                    // 12
    roll_q7,                     // 11
    {4'd0, light},               // 10
    mz, my, mx,                  //  9,  8,  7
    gz, gy, gx,                  //  6,  5,  4
    temp,                        //  3
    az, ay, ax                   //  2,  1,  0
  };

  // ---------------------------------------------------------------- fault injection
  // A button press arms one fault for the next frame; the counters let the
  // receiver's error counts be compared with what was injected.
  logic       inj_crc_press, inj_sync_press, inj_crc_arm, inj_sync_arm;
  logic [15:0] inj_count;
  debounce #(.CLK_HZ(CLK_HZ)) u_db_crc  (.clk, .reset, .in(btn_inj_crc),  .out(), .rise(inj_crc_press));
  debounce #(.CLK_HZ(CLK_HZ)) u_db_sync (.clk, .reset, .in(btn_inj_sync), .out(), .rise(inj_sync_press));
  always_ff @(posedge clk) begin
    if (reset) begin inj_crc_arm <= 1'b0; inj_sync_arm <= 1'b0; inj_count <= '0; end
    else begin
      if (inj_crc_press)  inj_crc_arm  <= 1'b1;
      if (inj_sync_press) inj_sync_arm <= 1'b1;
      if (telem_tick) begin                       // the framer samples the arm flags now
        inj_crc_arm  <= 1'b0;
        inj_sync_arm <= 1'b0;
        inj_count    <= inj_count + {7'd0, inj_sync_arm, 7'd0, inj_crc_arm};
      end
    end
  end

  logic [7:0] tx_data;
  logic       tx_valid, tx_ready, framer_busy;

  telemetry_framer #(.N_WORDS(N_WORDS)) u_framer (
    .clk, .reset, .send(telem_tick), .words, .inject_crc(inj_crc_arm), .inject_sync(inj_sync_arm),
    .data(tx_data), .valid(tx_valid), .ready(tx_ready), .busy(framer_busy));

  uart_transmitter #(.CLK_HZ(CLK_HZ), .BAUD(BAUD)) u_uart (
    .clk, .reset, .data(tx_data), .valid(tx_valid), .ready(tx_ready), .tx(uart_tx));

  // latency strobe: 100 us pulse when the framer latches the words for a frame
  localparam int STROBE_CLKS = CLK_HZ / 10_000;
  logic [$clog2(STROBE_CLKS+1)-1:0] strobe_t;
  always_ff @(posedge clk) begin
    if (reset)                strobe_t <= '0;
    else if (telem_tick)      strobe_t <= $bits(strobe_t)'(STROBE_CLKS);
    else if (strobe_t != 0)   strobe_t <= strobe_t - 1'b1;
  end
  assign lat_strobe = (strobe_t != 0);

  // ---------------------------------------------------------------- 7-segment display
  seven_seg_display #(.CLK_HZ(CLK_HZ)) u_display (
    .clk, .reset, .sel(sw_s[15:13]),
    .roll_q7, .pitch_q7, .yaw_q7, .target_roll_q7, .mag_yaw_q7,
    .light, .cmd_a, .cmd_b,
    .seg, .dp, .an);

  // ---------------------------------------------------------------- LEDs
  logic [25:0] blink;
  always_ff @(posedge clk) blink <= reset ? '0 : blink + 1'b1;

  logic [7:0] light_bar;           // 8-step "thermometer" of the light level
  always_comb
    for (int i = 0; i < 8; i++) light_bar[i] = (light[11:9] >= 3'(i)) && (light != 0);

  assign led = {light_bar, tilt_alarm, sun, (cmd_b != 0), (cmd_a != 0), calibrating, mag_ok, mpu_ok, blink[25]};

  // RGB LEDs at 1/16 brightness (full brightness is blinding)
  //   LED16: DAC source  0 red (roll), 1 green (light), 2 blue (wheel A), 3 white (triangle)
  //   LED17: green = SUN, blue = ECLIPSE, red = tilt alarm or a sensor fault
  logic dim;
  assign dim = (blink[3:0] == 4'd0);
  assign rgb[2] = dim && (dac_sel == 2'd0 || dac_sel == 2'd3);   // LED16 red
  assign rgb[1] = dim && (dac_sel == 2'd1 || dac_sel == 2'd3);   // LED16 green
  assign rgb[0] = dim && (dac_sel == 2'd2 || dac_sel == 2'd3);   // LED16 blue
  logic any_fault;
  assign any_fault = tilt_alarm || acc_disagree || mag_fault || shake || imu_fault || dac_fault;
  assign rgb[5] = dim && any_fault;                              // LED17 red: tilt alarm or sensor fault
  assign rgb[4] = dim && sun && !any_fault;                      // LED17 green
  assign rgb[3] = dim && !sun && !any_fault;                     // LED17 blue

endmodule
