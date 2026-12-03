// ============================================================================
// top_cubesat: Nexys A7 top level for the whole CubeSat demo.
// Pin names match constraints/nexys_a7.xdc. All logic is in cubesat_core.
//
//   Pmod JA : 1 = UART TX -> ESP32 D0,  2 = I2C SDA,  3 = I2C SCL,  5 = GND, 6 = 3.3V
//   (the motor driver is wired to the ESP32, not to the FPGA)
//   JA4     : latency strobe -> ESP32 D2
//   JXADC   : 1 = XA1_P (LDR divider), 7 = XA1_N (GND), 2 = XA2_P (DAC loopback), 8 = XA2_N (GND)
//   JB      : 1 = PWM DAC (to the RC filter), 2 = same PWM to an LED + 1k
//   JC      : 1..4 = Pmod DA2 SYNC, DINA, DINB, SCLK
// ============================================================================
module top_cubesat #(
    parameter int MAG_TYPE = 2          // 0 = QMC5883L, 1 = HMC5883L, 2 = QMC5883P (ours, address 0x2C)
) (
    input  logic        CLK100MHZ,
    input  logic        CPU_RESETN,      // active low
    input  logic [15:0] SW,
    input  logic        BTNC, BTNU, BTNR, BTND, BTNL,
    output logic [15:0] LED,
    output logic        LED16_R, LED16_G, LED16_B, LED17_R, LED17_G, LED17_B,
    output logic [6:0]  SEG,             // 7-segment: CA..CG (SEG[0] = CA), active low
    output logic        DP,
    output logic [7:0]  AN,

    output logic        UART_RXD_OUT,    // copy of the telemetry to the USB-UART (laptop)
    output logic        ja_uart_tx,
    inout  wire         ja_i2c_scl,
    inout  wire         ja_i2c_sda,

    output logic        ja_lat_strobe,   // JA4 -> ESP32 D2 (latency measurement)

    input  logic        vauxp3, vauxn3,    // JXADC 1/7: LDR
    input  logic        vauxp10, vauxn10,  // JXADC 2/8: DAC loopback

    output logic        jb_dac_pwm,        // JB1: PWM DAC -> RC filter
    output logic        jb_dac_led,        // JB2: PWM -> 1k -> LED
    output logic        jc_da2_sync_n, jc_da2_dina, jc_da2_dinb, jc_da2_sclk   // JC1..4: Pmod DA2
);
  logic scl_low, sda_low, uart_tx;

  // The design does not need to be fast, and the long fixed-point maths paths
  // do not fit in 10 ns. So everything runs from a 25 MHz clock made by dividing
  // the 100 MHz board clock by 4 (period 40 ns, plenty of slack).
  localparam int SYS_HZ = 25_000_000;
  logic [1:0] div;
  always_ff @(posedge CLK100MHZ) div <= div + 1'b1;
  logic clk;
  BUFG u_clk (.I(div[1]), .O(clk));

  // power-on / button reset, synchronised to the slow clock
  logic [1:0] rst_sync;
  always_ff @(posedge clk) rst_sync <= {rst_sync[0], ~CPU_RESETN};

  // Simple performance settings (final pass): I2C fast mode, 500 Hz IMU, 100 Hz telemetry at 460800 baud.
  // 390 kHz divides 25 MHz exactly (16 clocks per quarter bit). K_ACC/K_MAG one step slower keeps the
  // complementary-filter time constant close to the 200 Hz design (2^7 / 500 Hz = 0.26 s).
  cubesat_core #(.CLK_HZ(SYS_HZ), .MAG_TYPE(MAG_TYPE), .MAG_ROT90(1'b1), .MOUNT_VERT(1'b1),
                 .I2C_HZ(390_000), .SAMPLE_HZ(500), .TELEM_HZ(100), .BAUD(460_800),
                 .K_ACC(7), .K_MAG(8)) u_core (   // magnetometer is turned 90 deg on our breadboard
    .clk(clk), .reset(rst_sync[1]),
    .sw(SW), .btn_set_target(BTNC), .btn_recal(BTNU), .btn_dac_sel(BTNR), .btn_inj_crc(BTND), .btn_inj_sync(BTNL), .led(LED),
    .rgb({LED17_R, LED17_G, LED17_B, LED16_R, LED16_G, LED16_B}),
    .scl_low, .sda_low, .sda_in(ja_i2c_sda),
    .vauxp3, .vauxn3, .vauxp10, .vauxn10,
    .dac_pwm(jb_dac_pwm), .dac_led(jb_dac_led),
    .da2_sync_n(jc_da2_sync_n), .da2_dina(jc_da2_dina), .da2_dinb(jc_da2_dinb), .da2_sclk(jc_da2_sclk),
    .lat_strobe(ja_lat_strobe),
    .uart_tx,
    .seg(SEG), .dp(DP), .an(AN)
  );

  // open drain: drive 0 or let go (the pull-up resistors make it 1)
  assign ja_i2c_scl = scl_low ? 1'b0 : 1'bz;
  assign ja_i2c_sda = sda_low ? 1'b0 : 1'bz;

  assign ja_uart_tx   = uart_tx;
  assign UART_RXD_OUT = uart_tx;
endmodule
