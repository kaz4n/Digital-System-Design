// threshold detector with hysteresis, 2 states (LOW/HIGH)
// LOW -> HIGH when value > T_HI, HIGH -> LOW when value < T_LO. T_LO < T_HI so the state
// cannot chatter when value bounce between them
// DWELL = min samples to stay in a state after a change (0 = none), decide only on in_valid
// used 2 times in cubesat_core: sun/eclipse (light) and tilt alarm (max(|roll|,|pitch|) Q9.7)
module hysteresis_fsm #(
    parameter int W     = 12,
    parameter int T_HI  = 500,
    parameter int T_LO  = 250,
    parameter int DWELL = 0
) (
    input  logic         clk, reset,
    input  logic         in_valid,
    input  logic [W-1:0] value,
    output logic         state,           // 0 low, 1 high
    output logic         changed          // pulse on every change
);
  typedef enum logic { S_LOW = 1'b0, S_HIGH = 1'b1 } state_t;
  localparam int DW = (DWELL > 0) ? $clog2(DWELL + 1) : 1;

  state_t      st;
  logic [DW-1:0] dwell;                   // samples in this state (stop at DWELL)
  logic          dwell_done;
  assign dwell_done = (DWELL == 0) || (dwell >= DW'(DWELL));

  always_ff @(posedge clk) begin
    if (reset) begin
      st <= S_LOW; dwell <= '0; changed <= 1'b0;
    end else begin
      changed <= 1'b0;
      if (in_valid) begin
        if (!dwell_done) dwell <= dwell + 1'b1;
        case (st)
          S_LOW:  if (value > W'(T_HI) && dwell_done) begin st <= S_HIGH; dwell <= '0; changed <= 1'b1; end
          S_HIGH: if (value < W'(T_LO) && dwell_done) begin st <= S_LOW;  dwell <= '0; changed <= 1'b1; end
        endcase
      end
    end
  end

  assign state = st;
endmodule
