// ============================================================================
// top_cubesat: Nexys A7 top level for the whole CubeSat demo.
// Pin names match constraints/nexys_a7.xdc. All logic is in cubesat_core.
//
//   Pmod JA : 1 = UART TX -> ESP32 D0,  2 = I2C SCL,  3 = I2C SDA,  5 = GND, 6 = 3.3V
//   (the motor driver is wired to the ESP32, not to the FPGA)
//   JXADC   : 1 = XA1_P (LDR divider), 7 = XA1_N (GND)
// ============================================================================
module top_cubesat #(
    parameter int MAG_TYPE = 0          // 0 = QMC5883L, 1 = HMC5883L
) (
    input  logic        CLK100MHZ,
    input  logic        CPU_RESETN,      // active low
    input  logic [15:0] SW,
    input  logic        BTNC, BTNU,
    output logic [15:0] LED,

    output logic        UART_RXD_OUT,    // copy of the telemetry to the USB-UART (laptop)
    output logic        ja_uart_tx,
    inout  wire         ja_i2c_scl,
    inout  wire         ja_i2c_sda,

    input  logic        vauxp3, vauxn3
);
  logic scl_low, sda_low, uart_tx;

  // power-on / button reset, synchronised to the clock
  logic [1:0] rst_sync;
  always_ff @(posedge CLK100MHZ) rst_sync <= {rst_sync[0], ~CPU_RESETN};

  cubesat_core #(.MAG_TYPE(MAG_TYPE)) u_core (
    .clk(CLK100MHZ), .reset(rst_sync[1]),
    .sw(SW), .btn_set_target(BTNC), .btn_recal(BTNU), .led(LED),
    .scl_low, .sda_low, .sda_in(ja_i2c_sda),
    .vauxp3, .vauxn3,
    .uart_tx
  );

  // open drain: drive 0 or let go (the pull-up resistors make it 1)
  assign ja_i2c_scl = scl_low ? 1'b0 : 1'bz;
  assign ja_i2c_sda = sda_low ? 1'b0 : 1'bz;

  assign ja_uart_tx   = uart_tx;
  assign UART_RXD_OUT = uart_tx;
endmodule
