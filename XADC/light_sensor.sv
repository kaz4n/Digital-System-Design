// ============================================================================
// light_sensor: reads the LDR voltage divider with the FPGA's built-in ADC (XADC).
//
// Wiring (Nexys A7 Pmod JXADC):
//   JXADC pin 1 = XA1_P (A13) = VAUXP[3]  <- LDR divider output (measures 0 .. 1.0 V)
//   JXADC pin 7 = XA1_N (A14) = VAUXN[3]  <- GND
//
// The XADC measures 0 - 1 V; above 1 V it reads 4095. The pins are on a 3.3 V
// bank, so up to 3.3 V is safe (never 5 V). Divider used:
//
//     3.3V --[ 15k ]--[ LDR ]--+--[ 10k ]-- GND
//                              |
//                              +--> XA1_P      (XA1_N -> GND)
//
//   Vout = 3.3 * 10k / (25k + R_ldr)
//   LDR resistance DROPS with more light, so brighter = higher voltage:
//     R_ldr = 0 (never)  -> 1.32 V   (max: clipped to 4095, safe for the pin)
//     R_ldr = 1k bright  -> 1.27 V   (clipped to 4095)
//     R_ldr = 10k room   -> 0.94 V
//     R_ldr = 100k dark  -> 0.26 V
//
// How the XADC is used (simplest mode, no Vivado wizard needed):
//   - INIT_40: channel = VAUX3, continuous conversion, unipolar
//   - INIT_41: "single channel" mode (sequencer off), alarms off
//   - every time a conversion ends (EOC) we read the result register 0x13
//     through the DRP port: DEN = EOC, DADDR = 0x13.  Result = DO[15:4] (12 bits).
//
// Output `light` is 0..4095 (0 V .. 1 V), smoothed with a small IIR filter:
//   avg = avg + (new - avg) / 16
//
// In Verilator simulation there is no XADC, so a slow ramp is produced instead.
// ============================================================================
module light_sensor (
    input  logic        clk, reset,
    input  logic        vauxp3, vauxn3,   // analog pins
    output logic [11:0] light,            // filtered, 0..4095
    output logic [11:0] light_raw         // last conversion
);

  logic        new_sample;
  logic [11:0] sample;

`ifdef VERILATOR
  // ---------------------------------------------------------- simulation stub
  logic [9:0] div;
  always_ff @(posedge clk) begin
    if (reset) begin div <= '0; sample <= 12'd1000; new_sample <= 1'b0; end
    else begin
      div        <= div + 1'b1;
      new_sample <= (div == 0);
      if (div == 0) sample <= sample + 12'd1;
    end
  end
`else
  // ---------------------------------------------------------- real XADC
  logic        eoc, drdy;
  logic [15:0] do_bus;

  XADC #(
    .INIT_40(16'h0013),   // VAUX3, no averaging, continuous, unipolar
    .INIT_41(16'h3F3F),   // single channel mode, ADC calibration on, alarms off
    .INIT_42(16'h0400),   // ADCCLK = DCLK / 4 (DCLK is the 25 MHz system clock -> 6.25 MHz, within the 1-26 MHz limit)
    .INIT_48(16'h0000), .INIT_49(16'h0000), .INIT_4A(16'h0000), .INIT_4B(16'h0000),
    .INIT_4C(16'h0000), .INIT_4D(16'h0000), .INIT_4E(16'h0000), .INIT_4F(16'h0000),
    .SIM_MONITOR_FILE("xadc_sim.txt")
  ) u_xadc (
    .DCLK     (clk),
    .RESET    (reset),
    .VAUXP    ({12'd0, vauxp3, 3'd0}),
    .VAUXN    ({12'd0, vauxn3, 3'd0}),
    .VP       (1'b0),
    .VN       (1'b0),
    .CONVST   (1'b0),
    .CONVSTCLK(1'b0),
    .DADDR    (7'h13),     // status register of VAUX3
    .DEN      (eoc),       // read as soon as a conversion is finished
    .DWE      (1'b0),
    .DI       (16'h0000),
    .DO       (do_bus),
    .DRDY     (drdy),
    .EOC      (eoc),
    .ALM(), .BUSY(), .CHANNEL(), .EOS(), .JTAGBUSY(), .JTAGLOCKED(),
    .JTAGMODIFIED(), .MUXADDR(), .OT()
  );

  always_ff @(posedge clk) begin
    if (reset) begin sample <= '0; new_sample <= 1'b0; end
    else begin
      new_sample <= drdy;
      if (drdy) sample <= do_bus[15:4];
    end
  end
`endif

  // ---------------------------------------------------------- smoothing
  logic [15:0] avg;   // light * 16 (4 extra fraction bits)
  always_ff @(posedge clk) begin
    if (reset) avg <= '0;
    else if (new_sample)
      avg <= avg + 16'(($signed({1'b0, sample, 4'b0}) - $signed({1'b0, avg})) >>> 4);
  end

  assign light     = avg[15:4];
  assign light_raw = sample;

endmodule
