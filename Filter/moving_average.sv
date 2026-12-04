// moving average, y = (x[n] + ... + x[n-N+1])/N with N = 2^LOG2_N
// running sum, no adder tree: sum <= sum + x_new - x_oldest, then y = sum >> LOG2_N (shift, no divider)
// input UQ12.0 (xadc code). sum is W+LOG2_N bits (16 for N=16), N*4095 = 65520 < 65536 so no overflow
// and no saturation needed. output UQ12.0 truncated (round down, error < 1 LSB)
// after reset window is all zero so first N outputs ramp up (step settle in N samples)
// out_valid is 1 clock after in_valid
module moving_average #(
    parameter int W      = 12,
    parameter int LOG2_N = 4               // 16 samples
) (
    input  logic         clk, reset,
    input  logic         in_valid,
    input  logic [W-1:0] in,
    output logic         out_valid,
    output logic [W-1:0] out
);
  localparam int N = 1 << LOG2_N;

  logic [W-1:0]        window [N];         // last N samples, circular buffer
  logic [LOG2_N-1:0]   ptr;                // point to the oldest sample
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
