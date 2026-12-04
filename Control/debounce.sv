// debounce for a push button. 2 flip-flop synchronizer first, then out follow the input
// only after it is stable for MS ms. rise = 1 clock pulse for every clean press
module debounce #(
    parameter int CLK_HZ = 25_000_000,
    parameter int MS     = 20
) (
    input  logic clk, reset,
    input  logic in,                       // raw button, async
    output logic out,                      // clean level
    output logic rise                      // pulse on press
);
  localparam int N = CLK_HZ / 1000 * MS;
  logic [1:0]               sync;
  logic [$clog2(N+1)-1:0]   cnt;

  always_ff @(posedge clk) begin
    if (reset) begin
      sync <= '0; cnt <= '0; out <= 1'b0; rise <= 1'b0;
    end else begin
      sync <= {sync[0], in};
      rise <= 1'b0;
      if (sync[1] == out) cnt <= '0;
      else if (cnt == $bits(cnt)'(N - 1)) begin
        out <= sync[1]; cnt <= '0; rise <= sync[1];
      end else cnt <= cnt + 1'b1;
    end
  end
endmodule
