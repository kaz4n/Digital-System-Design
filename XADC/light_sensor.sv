// make the xadc conversion stream into clean samples with fixed rate
// keep the last conversion of each channel (VAUX3 = light, VAUX10 = DAC loopback), xadc is much faster than we need
// a clock enable at SAMPLE_HZ (1 kHz, no gated clock) take one sample of each = system sample rate (need >= 500 Hz)
// light go in 16 sample moving average (16 ms at 1 kHz)
// sample_valid = pulse, at this clock light_raw, light and dac_meas are all new
// scaling (unipolar 12 bit): V = code/4096 * 1.0 V, 1 LSB = 244 uV. all values UQ12.0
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
    output logic [11:0] light_raw,        // no filter
    output logic [11:0] light,            // moving average
    output logic [11:0] dac_meas,         // loopback channel
    output logic        light_conv        // pulse per VAUX3 conversion, for rate counter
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

  // tick -> (1 clk) light_raw valid -> moving average -> (1 clk) sample_valid
  logic raw_valid;
  always_ff @(posedge clk) raw_valid <= reset ? 1'b0 : tick;

  moving_average #(.W(12), .LOG2_N(MA_LOG2)) u_ma (
    .clk, .reset, .in_valid(raw_valid), .in(light_raw),
    .out_valid(sample_valid), .out(light));
endmodule
