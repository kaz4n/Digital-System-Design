// tb_display: check what seven_seg_display show on the 8 digits
// we read the segments of each digit back to text, for example "r  -12.5"
`timescale 1ns/1ps
module tb_display;
  logic clk = 0, reset = 1;
  always #20 clk = ~clk;                     // 25 MHz

  logic [2:0]         sel = 0;
  logic signed [15:0] roll_q7 = 0, pitch_q7 = 0, yaw_q7 = 0, target_roll_q7 = 0, mag_yaw_q7 = 0;
  logic [11:0]        light = 0;
  logic signed [12:0] cmd_a = 0, cmd_b = 0;
  logic [6:0] seg; logic dp; logic [7:0] an;

  // small CLK_HZ so the test is fast, refresh every 1000 clocks, 125 clocks per digit
  seven_seg_display #(.CLK_HZ(4000_000)) dut (.*);

  function automatic string seg_char(input logic [6:0] s);
    case (s)
      7'b1000000: return "0"; 7'b1111001: return "1"; 7'b0100100: return "2"; 7'b0110000: return "3";
      7'b0011001: return "4"; 7'b0010010: return "5"; 7'b0000010: return "6"; 7'b1111000: return "7";
      7'b0000000: return "8"; 7'b0010000: return "9"; 7'b1111111: return " "; 7'b0111111: return "-";
      7'b0101111: return "r"; 7'b0001100: return "P"; 7'b0010001: return "Y"; 7'b1000111: return "L";
      7'b0001000: return "A"; 7'b0000011: return "b"; 7'b0000111: return "t"; 7'b1000110: return "C";
      default:    return "?";
    endcase
  endfunction

  // read all 8 digits (left = digit 7), "." after the digit when its DP is on
  task automatic read_display(output string text);
    string ch [8]; bit dot [8];
    for (int n = 0; n < 8; n++) begin
      @(negedge clk); while (an != ~(8'b1 << n)) @(negedge clk);
      ch[n] = seg_char(seg); dot[n] = !dp;
    end
    text = "";
    for (int n = 7; n >= 0; n--) text = {text, ch[n], dot[n] ? "." : ""};
  endtask

  int errors = 0;
  task automatic check(input string what, input string expected);
    string got;
    repeat (2_100_000) @(negedge clk);       // more than one refresh (CLK_HZ/4 = 1_000_000 clocks)
    read_display(got);
    if (got == expected) $display("ok    %-28s \"%s\"", what, got);
    else begin $display("FAIL  %-28s got \"%s\" expected \"%s\"", what, got, expected); errors++; end
  endtask

  initial begin
    repeat (5) @(negedge clk); reset = 0;
    roll_q7 = -16'sd1600;  sel = 0; check("roll -12.5",      "r   -12.5");
    roll_q7 = 16'sd64;              check("roll 0.5",        "r     0.5");
    pitch_q7 = 16'sd384;   sel = 1; check("pitch 3.0",       "P     3.0");
    yaw_q7 = 16'sd23040;   sel = 2; check("yaw 180.0",       "Y   180.0");
    light = 12'd3860;      sel = 3; check("light 3860",      "L   3860");
    cmd_a = -13'sd320;     sel = 4; check("wheel A -320",    "A   -320");
    cmd_b = 13'sd0;        sel = 5; check("wheel B 0",       "b      0");
    target_roll_q7 = -16'sd13; sel = 6; check("target -0.1", "t    -0.1");
    mag_yaw_q7 = 16'sd11149;   sel = 7; check("compass 87.1", "C    87.1");
    $display("--------------------------------------------");
    if (errors == 0) $display("PASS: seven_seg_display");
    else             $display("FAIL: seven_seg_display (%0d errors)", errors);
    $display("--------------------------------------------");
    $finish;
  end
endmodule
