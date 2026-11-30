// Baud tick generator: `baud` is high for ONE clock every clock_rate/baud_rate clocks.
module uart_baud_gen #(parameter int clock_rate = 100_000_000 , parameter int baud_rate = 115200)(
    input  logic clk, reset,
    input  logic restart,   // clears the counter: the next tick comes one full bit period later
    output logic baud);
     localparam int clk_divisor = clock_rate / baud_rate;
  logic [15:0]counter;

  always_ff@(posedge clk)
  begin
    // restart is used by uart_tx when a new byte starts. Without it the start
    // bit could end at a baud tick that is already very close, making the
    // start bit too short (the receiver then reads the wrong bits).
    if (reset || restart) begin
    counter<= '0;
    baud<='0;
    end
    //should be else if, otherwise the reset will fire and still the counter could fire at the
    //same time and the outputs do not care about the reset, therefore we should make them dependent
    //with else if
    else if(counter == clk_divisor -1 ) begin
      baud <= '1;
      counter <= '0; end
    else
      begin
      counter <= counter + 1;
         baud <= '0;
      end
  end

endmodule
