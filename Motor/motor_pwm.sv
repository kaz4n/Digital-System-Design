// ============================================================================
// motor_pwm: signed command -> PWM + direction pins for an H-bridge
// (works with L298N: ENA/IN1/IN2, and TB6612FNG: PWMA/AIN1/AIN2, STBY = 1).
//
//   cmd = +4095 : full speed forward   (in1 = 1, in2 = 0, pwm 100 %)
//   cmd =     0 : coast                (in1 = 0, in2 = 0)
//   cmd = -2048 : half speed backward  (in1 = 0, in2 = 1, pwm  50 %)
//
// PWM frequency = CLK / 2^12 = 24.4 kHz (above hearing, fine for both drivers).
// ============================================================================
module motor_pwm (
    input  logic               clk, reset,
    input  logic signed [12:0] cmd,       // -4095 .. +4095
    output logic               pwm,
    output logic               in1,
    output logic               in2
);
  logic [11:0] counter;
  logic [11:0] duty;

  assign duty = (cmd < 0) ? 12'(-cmd) : 12'(cmd);

  always_ff @(posedge clk) begin
    if (reset) begin
      counter <= '0;
      pwm <= 1'b0; in1 <= 1'b0; in2 <= 1'b0;
    end else begin
      counter <= counter + 1'b1;
      pwm     <= (counter < duty);
      in1     <= (cmd > 0);
      in2     <= (cmd < 0);
    end
  end
endmodule
