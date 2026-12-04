// run the Artix-7 XADC and give every finished conversion
// channels (Nexys A7 JXADC, unipolar 0..1.0 V = code 0..4095):
// VAUX3 = JXADC pin 1/7 (A13/A14) LDR divider, VAUX10 = pin 2/8 (A15/A16) DAC loopback
// pins are 3.3 V bank but only 0..1 V is valid reading (above 1 V = 4095). never 5 V, never negative
// config (INIT_xx = registers 0x40.., UG480): 0x41 = 0x2F3F continuous sequence + calibration, alarms off
// 0x42 = 0x0800 ADCCLK = DCLK/8 = 3.125 MHz, 0x48 = 0x0001 sequence has calibration,
// 0x49 = 0x0408 sequence has VAUX3 and VAUX10, 0x4F = 0x0408 longer acquisition (LDR divider have high impedance)
// at each EOC read the result register with address = channel number (0x13 or 0x1A) through DRP (DEN = EOC, DADDR = CHANNEL)
// result = DO[15:4]. output: conv_valid pulse once per conversion with conv_chan and conv_code
// in Verilator simulation there is no XADC so a stub make the code stream
module xadc_reader (
    input  logic        clk, reset,
    input  logic        vauxp3, vauxn3, vauxp10, vauxn10,
    output logic        conv_valid,
    output logic [4:0]  conv_chan,         // 19 = VAUX3, 26 = VAUX10
    output logic [11:0] conv_code
);
`ifdef VERILATOR
  // simulation stub
  // a conversion every 256 clocks, alternating VAUX3 (ramp from 1000, stops at 4000)
  // and VAUX10 (constant 1234)
  logic [7:0]  div;
  logic        which;
  logic [11:0] ramp;
  always_ff @(posedge clk) begin
    if (reset) begin div <= '0; which <= 1'b0; ramp <= 12'd1000; conv_valid <= 1'b0; conv_chan <= '0; conv_code <= '0; end
    else begin
      div        <= div + 1'b1;
      conv_valid <= (div == 0);
      if (div == 0) begin
        which     <= ~which;
        conv_chan <= which ? 5'd26 : 5'd19;
        conv_code <= which ? 12'd1234 : ramp;
        if (!which && ramp < 12'd4000) ramp <= ramp + 12'd1;   // rise, then stay bright
      end
    end
  end
`else
  // real XADC
  logic        eoc, drdy;
  logic [4:0]  channel, chan_q;
  logic [15:0] do_bus;

  XADC #(
    .INIT_40(16'h0000),   // averaging off
    .INIT_41(16'h2F3F),   // continuous sequence, calibration on, alarms off
    .INIT_42(16'h0800),   // ADCCLK = DCLK / 8
    .INIT_48(16'h0001),   // sequence: calibration
    .INIT_49(16'h0408),   // sequence: VAUX3 + VAUX10
    .INIT_4A(16'h0000), .INIT_4B(16'h0000),   // no averaging
    .INIT_4C(16'h0000), .INIT_4D(16'h0000),   // unipolar
    .INIT_4E(16'h0000), .INIT_4F(16'h0408),   // long acquisition on VAUX3, VAUX10
    .SIM_MONITOR_FILE("xadc_sim.txt")
  ) u_xadc (
    .DCLK     (clk),
    .RESET    (reset),
    .VAUXP    ({5'd0, vauxp10, 6'd0, vauxp3, 3'd0}),
    .VAUXN    ({5'd0, vauxn10, 6'd0, vauxn3, 3'd0}),
    .VP       (1'b0),
    .VN       (1'b0),
    .CONVST   (1'b0),
    .CONVSTCLK(1'b0),
    .DADDR    ({2'b00, channel}),   // result register of the channel we just converted
    .DEN      (eoc),
    .DWE      (1'b0),
    .DI       (16'h0000),
    .DO       (do_bus),
    .DRDY     (drdy),
    .EOC      (eoc),
    .CHANNEL  (channel),
    .ALM(), .BUSY(), .EOS(), .JTAGBUSY(), .JTAGLOCKED(),
    .JTAGMODIFIED(), .MUXADDR(), .OT()
  );

  always_ff @(posedge clk) begin
    if (reset) begin conv_valid <= 1'b0; conv_chan <= '0; conv_code <= '0; chan_q <= '0; end
    else begin
      if (eoc) chan_q <= channel;               // remember the channel of this DRP read
      conv_valid <= drdy;
      if (drdy) begin conv_chan <= chan_q; conv_code <= do_bus[15:4]; end
    end
  end
`endif
endmodule
