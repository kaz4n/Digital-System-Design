// ============================================================================
// light_sensor: turns the XADC conversion stream into clean, fixed-rate samples.
//
//   xadc_reader --(conv_valid, chan, code)--> light_sensor
//
// 1. Keeps the latest conversion of each channel (VAUX3 = light, VAUX10 = DAC
//    loopback). The XADC converts much faster (tens of kHz per channel) than
//    the control loop needs.
// 2. A clock enable at SAMPLE_HZ (1 kHz, no gated clock) takes one sample of
//    each: this is the system sampling rate (>= 500 Hz required).
// 3. Light goes through a 16-sample moving average (Filter/moving_average.sv,
//    16 ms window at 1 kHz).
// 4. sample_valid: 1-clock pulse; at that clock light_raw, light and dac_meas
//    are all new and stay stable until the next pulse.
//
// Scaling (unipolar XADC, 12 bit): V = code / 4096 * 1.0 V  (1 LSB = 244 uV).
//   light_raw : UQ12.0, last VAUX3 code
//   light     : UQ12.0, moving average of light_raw
//   dac_meas  : UQ12.0, last VAUX10 code (RC node of the PWM DAC)
// ============================================================================
module light_sensor #(
    parameter int CLK_HZ    = 25_000_000,
    parameter int SAMPLE_HZ = 1000,
    parameter int MA_LOG2   = 4
) (
    input  logic        clk, reset,
    input  logic        conv_valid,
    input  logic [4:0]  conv_chan,
    input  logic [11:0] conv_code,
    output logic        sample_valid,
    output logic [11:0] light_raw,        // unfiltered sample
    output logic [11:0] light,            // moving average
    output logic [11:0] dac_meas,         // loopback channel
    output logic        light_conv        // 1-clock pulse per VAUX3 conversion (rate counter)
);
  localparam logic [4:0] CH_LIGHT = 5'd19;   // VAUX3
  localparam logic [4:0] CH_LOOP  = 5'd26;   // VAUX10
  localparam int         DIV      = CLK_HZ / SAMPLE_HZ;

  logic [11:0] last_light, last_loop;
  logic [$clog2(DIV)-1:0] t;
  logic        tick;

  always_ff @(posedge clk) begin
    if (reset) begin
      last_light <= '0; last_loop <= '0; t <= '0; tick <= 1'b0;
      light_raw <= '0; dac_meas <= '0;
    end else begin
      if (conv_valid && conv_chan == CH_LIGHT) last_light <= conv_code;
      if (conv_valid && conv_chan == CH_LOOP)  last_loop  <= conv_code;
      tick <= (t == $bits(t)'(DIV - 1));
      t    <= (t == $bits(t)'(DIV - 1)) ? '0 : t + 1'b1;
      if (tick) begin light_raw <= last_light; dac_meas <= last_loop; end
    end
  end
  assign light_conv = conv_valid && conv_chan == CH_LIGHT;

  // tick -> (1 clock) light_raw valid -> moving average -> (1 clock) sample_valid
  logic raw_valid;
  always_ff @(posedge clk) raw_valid <= reset ? 1'b0 : tick;

  moving_average #(.W(12), .LOG2_N(MA_LOG2)) u_ma (
    .clk, .reset, .in_valid(raw_valid), .in(light_raw),
    .out_valid(sample_valid), .out(light));
endmodule
