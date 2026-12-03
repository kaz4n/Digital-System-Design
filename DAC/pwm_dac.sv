// ============================================================================
// pwm_dac: 12-bit PWM "DAC" (replaces the Pmod DA2, approved by the instructor).
//
//   pwm = 1 while counter < duty,   counter = 0 .. 4095 free running
//   -> PWM frequency = CLK / 4096 = 6.1 kHz at 25 MHz
//   -> average voltage = 3.3 V * code / 4096 (0 .. 3.299 V)
// An RC low-pass filter outside the FPGA turns the PWM into a DC voltage
// (see docs/hardware.md: 30k / 10k divider + 10 uF, full scale 0.825 V, so the
// XADC can read it back on VAUX10).
//
// A new code is accepted on in_valid at any time but only copied into `duty`
// when the counter wraps, so a PWM period is never cut short (no glitches).
// Codes are UQ12.0, 0..4095, already bounded by the 12-bit port.
// `update` pulses when a new code takes effect.
// ============================================================================
module pwm_dac #(
    parameter int W = 12
) (
    input  logic         clk, reset,
    input  logic         in_valid,
    input  logic [W-1:0] code,
    output logic         pwm,
    output logic         update
);
  logic [W-1:0] cnt, duty, pending;
  logic         have_new;

  always_ff @(posedge clk) begin
    if (reset) begin
      cnt <= '0; duty <= '0; pending <= '0; have_new <= 1'b0; pwm <= 1'b0; update <= 1'b0;
    end else begin
      cnt    <= cnt + 1'b1;
      update <= 1'b0;
      if (in_valid) begin pending <= code; have_new <= 1'b1; end
      if (&cnt && (have_new || in_valid)) begin            // end of period: load the new duty
        duty     <= in_valid ? code : pending;
        have_new <= 1'b0;
        update   <= 1'b1;
      end
      pwm <= (cnt < duty);                                  // registered output, no glitches
    end
  end
endmodule
