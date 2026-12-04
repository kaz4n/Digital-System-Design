// check the DAC output, analog vs digital. fpga know the code it send, and read the RC filtered
// PWM back on XADC VAUX10. if they dont agree the output is broken (wire off, filter short, ...)
// expected = code*GAIN/4096 (GAIN is the loopback gain we measured, 2695 = 0.658 on our breadboard)
// |dac_meas - expected| > TOL for N_SET samples -> dac_fault = 1, <= TOL for N_CLR samples -> 0
// TOL = 250 LSB (about 7 % of full scale) cover the RC lag of the 1 Hz triangle and the xadc noise
// N_SET = 100 samples ignore the step when BTNR change the source
// fixed point: code UQ12.0 * GAIN UQ0.12 = 24 bit, >>12 gives UQ12.0
module dac_monitor #(
    parameter int GAIN  = 2695,
    parameter int TOL   = 250,
    parameter int N_SET = 100,
    parameter int N_CLR = 100
) (
    input  logic        clk, reset,
    input  logic        sample_valid,          // new xadc sample, 1 kHz
    input  logic [11:0] code,                  // code we send to the DAC
    input  logic [11:0] dac_meas,              // xadc VAUX10 code
    output logic        dac_fault
);
  logic [23:0] prod;
  logic [11:0] expected;
  logic [12:0] diff;
  logic        bad;
  assign prod     = 24'(code) * 24'(GAIN);
  assign expected = prod[23:12];
  assign diff     = (dac_meas > expected) ? 13'(dac_meas - expected) : 13'(expected - dac_meas);
  assign bad      = diff > 13'(TOL);

  localparam int CW = $clog2((N_SET > N_CLR ? N_SET : N_CLR) + 1);
  logic [CW-1:0] n;

  always_ff @(posedge clk) begin
    if (reset) begin
      dac_fault <= 1'b0; n <= '0;
    end else if (sample_valid) begin
      if (bad != dac_fault) begin                       // condition is different from the flag, so count
        if (n == CW'((dac_fault ? N_CLR : N_SET) - 1)) begin dac_fault <= bad; n <= '0; end
        else n <= n + 1'b1;
      end else n <= '0;
    end
  end
endmodule
