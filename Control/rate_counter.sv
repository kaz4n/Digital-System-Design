// ============================================================================
// rate_counter: counts `pulse` events in each 1-second window of the system
// clock and holds the result in `rate` (events per second, saturating).
// Used to measure the XADC sample rate, DAC update rate, ... on the FPGA's own
// clock and send them in the telemetry (evidence without an oscilloscope).
// ============================================================================
module rate_counter #(
    parameter int CLK_HZ = 25_000_000,
    parameter int W      = 16
) (
    input  logic         clk, reset,
    input  logic         pulse,
    output logic [W-1:0] rate
);
  logic [$clog2(CLK_HZ)-1:0] t;
  logic [W-1:0]              cnt;
  always_ff @(posedge clk) begin
    if (reset) begin
      t <= '0; cnt <= '0; rate <= '0;
    end else if (t == $bits(t)'(CLK_HZ - 1)) begin
      t    <= '0;
      rate <= cnt;
      cnt  <= W'(pulse);
    end else begin
      t <= t + 1'b1;
      if (pulse && !(&cnt)) cnt <= cnt + 1'b1;
    end
  end
endmodule
