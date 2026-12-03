// ============================================================================
// dac_monitor: analog-vs-digital cross-check of the DAC output.
//
// The FPGA knows the code it commands (digital) and measures the RC-filtered
// PWM voltage back on XADC VAUX10 (analog). If the two disagree, the analog
// output is broken (wire off, filter shorted, PWM pin stuck):
//
//   expected = code * GAIN / 4096          (GAIN = measured loop-back gain in Q0.12,
//                                           2695 = 0.658 on our breadboard)
//   |dac_meas - expected| > TOL  for N_SET consecutive XADC samples -> dac_fault = 1
//   |dac_meas - expected| <= TOL for N_CLR consecutive samples      -> dac_fault = 0
//
// TOL = 250 LSB (61 mV, 7 % of the 0.66 V full scale) covers the RC lag on a
// 1 Hz triangle and XADC noise; N_SET = 100 samples (100 ms at 1 kHz) ignores
// the short transient when BTNR switches the DAC source (a step).
// Fixed point: code UQ12.0 x GAIN UQ0.12 -> 24-bit product, >> 12 -> UQ12.0.
// ============================================================================
module dac_monitor #(
    parameter int GAIN  = 2695,
    parameter int TOL   = 250,
    parameter int N_SET = 100,
    parameter int N_CLR = 100
) (
    input  logic        clk, reset,
    input  logic        sample_valid,          // new XADC sample (1 kHz)
    input  logic [11:0] code,                  // commanded DAC code
    input  logic [11:0] dac_meas,              // XADC VAUX10 code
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
      if (bad != dac_fault) begin                       // condition differs from the flag: count
        if (n == CW'((dac_fault ? N_CLR : N_SET) - 1)) begin dac_fault <= bad; n <= '0; end
        else n <= n + 1'b1;
      end else n <= '0;
    end
  end
endmodule
