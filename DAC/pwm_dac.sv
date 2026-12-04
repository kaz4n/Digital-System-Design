// 12 bit PWM "DAC" (instead of Pmod DA2, the instructor approved this)
// pwm = 1 while counter < duty, counter free run 0..4095 -> 6.1 kHz at 25 MHz
// average voltage = 3.3 V * code/4096. RC filter outside the FPGA make it DC (see docs/hardware.md)
// new code can come any time on in_valid but we copy it to duty only when counter wrap,
// so the PWM period is never cut (no glitch). update pulse when new code start to work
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
      if (&cnt && (have_new || in_valid)) begin            // end of period, load new duty
        duty     <= in_valid ? code : pending;
        have_new <= 1'b0;
        update   <= 1'b1;
      end
      pwm <= (cnt < duty);                                  // registered output, no glitch
    end
  end
endmodule
