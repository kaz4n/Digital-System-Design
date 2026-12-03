// ============================================================================
// hysteresis_fsm: two-state threshold detector with hysteresis.
//
//   state LOW  -> HIGH when value >  T_HI   (and the dwell time has passed)
//   state HIGH -> LOW  when value <  T_LO   (and the dwell time has passed)
//   T_LO < T_HI: a value bouncing between T_LO and T_HI can never make the
//   state chatter, because each direction needs a different threshold.
//
// DWELL = minimum number of samples to stay in a state after a transition
// (0 = none). Only evaluated on in_valid (one decision per sample).
//
// Used twice in cubesat_core:
//   Sun / eclipse : value = filtered light, LOW = ECLIPSE (wheels off), HIGH = SUN
//   Tilt alarm    : value = max(|roll|, |pitch|) in Q9.7 deg, LOW = OK, HIGH = ALARM
// ============================================================================
module hysteresis_fsm #(
    parameter int W     = 12,
    parameter int T_HI  = 500,
    parameter int T_LO  = 250,
    parameter int DWELL = 0
) (
    input  logic         clk, reset,
    input  logic         in_valid,
    input  logic [W-1:0] value,
    output logic         state,           // 0 = LOW, 1 = HIGH
    output logic         changed          // 1-clock pulse on every transition
);
  typedef enum logic { S_LOW = 1'b0, S_HIGH = 1'b1 } state_t;
  localparam int DW = (DWELL > 0) ? $clog2(DWELL + 1) : 1;

  state_t      st;
  logic [DW-1:0] dwell;                   // samples spent in this state (saturates)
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
