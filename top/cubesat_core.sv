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
//   SW[0]    enable wheel A (yaw)          SW[2]  invert wheel A direction
//   SW[1]    enable wheel B (roll)         SW[3]  invert wheel B direction
//   SW[7:4]  Kp select (Kp = SW*16 per deg)
//   SW[11:8] Kd select (Kd = SW*4 per deg/s)
//   SW[15:13] what the 7-segment display shows (see Display/seven_seg_display.sv)
//   BTNC     target = current orientation ("hold this attitude")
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
    parameter int CAL_LOG2   = 8
) (
    input  logic        clk, reset,
    input  logic [15:0] sw,
    input  logic        btn_set_target, btn_recal,
    output logic [15:0] led,

    // I2C (open drain)
    output logic        scl_low, sda_low,
    input  logic        sda_in,

    // light sensor analog pins
    input  logic        vauxp3, vauxn3,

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

  logic [11:0] light, light_raw;
  light_sensor u_light (.clk, .reset, .vauxp3, .vauxn3, .light, .light_raw);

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
  logic signed [15:0] mx_body, my_body;
  assign mx_body = MAG_ROT90 ? my       : mx;
  assign my_body = MAG_ROT90 ? 16'(-mx) : my;

  attitude_filter #(.SAMPLE_HZ(SAMPLE_HZ), .CAL_LOG2(CAL_LOG2)) u_att (
    .clk, .reset, .recal(recal_pulse),
    .sample_valid, .ax, .ay, .az, .gx, .gy, .gz, .mx(mx_body), .my(my_body), .mz, .mpu_ok, .mag_ok,
    .out_valid(att_valid), .calibrating,
    .roll, .pitch, .yaw, .acc_roll, .acc_pitch, .mag_yaw, .rate_x, .rate_y, .rate_z,
    .roll_q7, .pitch_q7, .yaw_q7, .acc_roll_q7, .acc_pitch_q7, .mag_yaw_q7);

  // ---------------------------------------------------------------- target
  logic signed [31:0] target_yaw, target_roll;
  logic               cal_prev;
  always_ff @(posedge clk) begin
    if (reset) begin
      target_yaw <= '0; target_roll <= '0; cal_prev <= 1'b1;
    end else begin
      cal_prev <= calibrating;
      if (set_target_pulse || (cal_prev && !calibrating)) begin
        target_yaw  <= yaw;
        target_roll <= roll;
      end
    end
  end

  // ---------------------------------------------------------------- control
  logic               run_ok, en_a, en_b;
  logic signed [12:0] cmd_a, cmd_b;
  assign run_ok = mpu_ok && !calibrating;          // never spin the wheels on bad data
  assign en_a   = sw_s[0] && run_ok;
  assign en_b   = sw_s[1] && run_ok;

  attitude_controller u_ctrl (
    .clk, .reset, .update(att_valid),
    .enable_a(en_a), .enable_b(en_b), .invert_a(sw_s[2]), .invert_b(sw_s[3]),
    .kp_sel(sw_s[7:4]), .kd_sel(sw_s[11:8]),
    .yaw, .roll, .target_yaw, .target_roll, .rate_z, .rate_x,
    .cmd_a, .cmd_b);


  // ---------------------------------------------------------------- telemetry
  localparam int N_WORDS   = 23;
  localparam int TELEM_DIV = CLK_HZ / TELEM_HZ;

  logic [$clog2(TELEM_DIV)-1:0] telem_cnt;
  logic                         telem_tick;
  logic [15:0]                  frame_count;
  always_ff @(posedge clk) begin
    if (reset) begin
      telem_cnt <= '0; telem_tick <= 1'b0; frame_count <= '0;
    end else begin
      telem_tick <= (telem_cnt == TELEM_DIV - 1);
      telem_cnt  <= (telem_cnt == TELEM_DIV - 1) ? '0 : telem_cnt + 1'b1;
      if (telem_tick) frame_count <= frame_count + 1'b1;
    end
  end

  logic signed [15:0] target_roll_q7, target_yaw_q7;
  logic [1:0]         unused_ovf, unused_inx;
  fixed_point_converter #(.IN_W(32), .IN_F(16), .OUT_W(16), .OUT_F(7)) cv_tr (
    .x(target_roll), .y(target_roll_q7), .ovf(unused_ovf[0]), .inx(unused_inx[0]));
  fixed_point_converter #(.IN_W(32), .IN_F(16), .OUT_W(16), .OUT_F(7)) cv_ty (
    .x(target_yaw),  .y(target_yaw_q7),  .ovf(unused_ovf[1]), .inx(unused_inx[1]));

  logic [15:0] status;
  assign status = {sw_s[11:8], sw_s[7:4], 1'b0, sw_s[3], sw_s[2], en_b, en_a, calibrating, mag_ok, mpu_ok};

  // word i lives in bits [16*i +: 16]  (keep in sync with docs/telemetry_frame.md)
  logic [N_WORDS*16-1:0] words;
  assign words = {
    frame_count,                 // 22
    status,                      // 21
    16'(cmd_b), 16'(cmd_a),      // 20, 19
    target_yaw_q7,               // 18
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

  logic [7:0] tx_data;
  logic       tx_valid, tx_ready, framer_busy;

  telemetry_framer #(.N_WORDS(N_WORDS)) u_framer (
    .clk, .reset, .send(telem_tick), .words,
    .data(tx_data), .valid(tx_valid), .ready(tx_ready), .busy(framer_busy));

  uart_transmitter #(.CLK_HZ(CLK_HZ), .BAUD(BAUD)) u_uart (
    .clk, .reset, .data(tx_data), .valid(tx_valid), .ready(tx_ready), .tx(uart_tx));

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

  assign led = {light_bar, 2'b00, (cmd_b != 0), (cmd_a != 0), calibrating, mag_ok, mpu_ok, blink[25]};

endmodule
