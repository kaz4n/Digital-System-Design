// ============================================================================
// moving_average: y = (x[n] + x[n-1] + ... + x[n-N+1]) / N,   N = 2^LOG2_N
//
// Running-sum implementation (no adder tree):
//     sum <= sum + x_new - x_oldest        (x_oldest leaves the window)
//     y    = sum >> LOG2_N                 (divide by N = shift, no divider)
//
// Fixed point: input UQ12.0 (XADC code 0..4095). The sum needs W + LOG2_N bits
// (16 bits for W = 12, N = 16): N * 4095 = 65520 < 65536, so it can never
// overflow and needs no saturation. The output is UQ12.0 again, truncated
// (always rounds down, error < 1 LSB).
// After reset the window is full of zeros, so the first N outputs ramp up
// (step response settles in exactly N samples).
// Handshake: one output per input. out_valid is a 1-clock pulse one clock
// after in_valid; `out` is stable until the next out_valid.
// ============================================================================
module moving_average #(
    parameter int W      = 12,
    parameter int LOG2_N = 4               // window = 16 samples
) (
    input  logic         clk, reset,
    input  logic         in_valid,
    input  logic [W-1:0] in,
    output logic         out_valid,
    output logic [W-1:0] out
);
  localparam int N = 1 << LOG2_N;

  logic [W-1:0]        window [N];         // last N samples (circular buffer)
  logic [LOG2_N-1:0]   ptr;                // oldest sample
  logic [W+LOG2_N-1:0] sum;

  always_ff @(posedge clk) begin
    if (reset) begin
      for (int i = 0; i < N; i++) window[i] <= '0;
      ptr <= '0; sum <= '0; out_valid <= 1'b0;
    end else begin
      out_valid <= in_valid;
      if (in_valid) begin
        sum         <= sum + (W+LOG2_N)'(in) - (W+LOG2_N)'(window[ptr]);
        window[ptr] <= in;
        ptr         <= ptr + 1'b1;
      end
    end
  end

  assign out = sum[W+LOG2_N-1:LOG2_N];
endmodule
