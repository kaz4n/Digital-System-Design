// ============================================================================
// seven_seg_display: shows one value on the Nexys A7's 8-digit display.
//
// SW[15:13] picks the value; the left digit shows a letter saying which one:
//
//   SW15..13  letter  value                       example
//   000       r       roll        (degrees, 0.1)  r    -12.5
//   001       P       pitch       (degrees, 0.1)  P      3.0
//   010       Y       yaw         (degrees, 0.1)  Y    145.2
//   011       L       light       (0 .. 4095)     L     3860
//   100       A       wheel A cmd (-4095..4095)   A    -320
//   101       b       wheel B cmd (-4095..4095)   b      64
//   110       t       target roll (degrees, 0.1)  t      2.3
//   111       C       compass (magnetometer yaw)  C     87.1
//
// Angles come in Q9.7 (128 = 1 degree) and are shown with one decimal.
// The shown value is refreshed 4 times per second so it is readable.
//
// Display hardware: 8 digits share the segment lines (CA..CG, DP, active low);
// AN[i] = 0 switches digit i on. We light one digit at a time, ~1 kHz each,
// fast enough that the eye sees all eight.
// ============================================================================
module seven_seg_display #(
    parameter int CLK_HZ = 25_000_000
) (
    input  logic               clk, reset,
    input  logic [2:0]         sel,
    input  logic signed [15:0] roll_q7, pitch_q7, yaw_q7, target_roll_q7, mag_yaw_q7,
    input  logic [11:0]        light,
    input  logic signed [12:0] cmd_a, cmd_b,
    output logic [6:0]         seg,     // seg[0] = A ... seg[6] = G, active low
    output logic               dp,      // decimal point, active low
    output logic [7:0]         an       // digit enables, active low
);
  // ---------------------------------------------------------------- pick the value
  logic signed [15:0] value;     // angle in Q9.7, or a plain integer
  logic               is_angle;
  logic [6:0]         letter;
  always_comb begin
    is_angle = 1'b1;
    case (sel)
      3'd0: begin value = roll_q7;        letter = 7'b0101111; end   // r
      3'd1: begin value = pitch_q7;       letter = 7'b0001100; end   // P
      3'd2: begin value = yaw_q7;         letter = 7'b0010001; end   // Y
      3'd3: begin value = 16'(light);     letter = 7'b1000111; is_angle = 1'b0; end   // L
      3'd4: begin value = 16'(cmd_a);     letter = 7'b0001000; is_angle = 1'b0; end   // A
      3'd5: begin value = 16'(cmd_b);     letter = 7'b0000011; is_angle = 1'b0; end   // b
      3'd6: begin value = target_roll_q7; letter = 7'b0000111; end   // t
      default: begin value = mag_yaw_q7;  letter = 7'b1000110; end   // C
    endcase
  end

  // ---------------------------------------------------------------- to a positive number
  // angle: tenths of a degree = |q7| * 10 / 128   (at most 2560 * 10 -> fits)
  logic        negative;
  logic [15:0] mag;
  logic [19:0] tenths;
  logic [13:0] number;           // 0 .. 9999
  assign negative = value < 0;
  assign mag      = negative ? 16'(-value) : 16'(value);
  assign tenths   = (20'(mag) * 20'd10) >> 7;
  assign number   = is_angle ? ((tenths > 9999) ? 14'd9999 : 14'(tenths))
                             : ((mag > 9999)    ? 14'd9999 : 14'(mag));

  // ---------------------------------------------------------------- binary -> 4 decimal digits
  // "double dabble": shift the bits in one by one; before each shift, add 3 to
  // any decimal digit that is 5 or more (so it carries correctly after the shift).
  function automatic logic [15:0] to_bcd(input logic [13:0] bin);
    logic [15:0] bcd;
    bcd = '0;
    for (int i = 13; i >= 0; i--) begin
      for (int d = 0; d < 4; d++)
        if (bcd[4*d +: 4] >= 4'd5) bcd[4*d +: 4] = bcd[4*d +: 4] + 4'd3;
      bcd = {bcd[14:0], bin[i]};
    end
    return bcd;
  endfunction

  // ---------------------------------------------------------------- latch 4x per second
  localparam int SHOW_DIV = CLK_HZ / 4;
  logic [$clog2(SHOW_DIV)-1:0] show_cnt;
  logic [15:0] bcd;
  logic        neg_shown, angle_shown;
  logic [6:0]  letter_shown;
  logic [2:0]  sel_prev;
  always_ff @(posedge clk) begin
    if (reset) begin
      show_cnt <= '0; bcd <= '0; neg_shown <= 1'b0; angle_shown <= 1'b0;
      letter_shown <= 7'h7F; sel_prev <= '0;
    end else begin
      show_cnt <= (show_cnt == SHOW_DIV - 1) ? '0 : show_cnt + 1'b1;
      sel_prev <= sel;
      if (show_cnt == 0 || sel != sel_prev) begin   // also update at once when a switch moves
        bcd          <= to_bcd(number);
        neg_shown    <= negative && (number != 0);
        angle_shown  <= is_angle;
        letter_shown <= letter;
      end
    end
  end

  // ---------------------------------------------------------------- what each digit shows
  // digit 7 = letter, 3..0 = number (leading zeros blank; for angles digit 1 is
  // always shown and carries the decimal point: "0.5"), minus sign just left of the number
  function automatic logic [6:0] digit_segs(input logic [3:0] n);
    case (n)
      4'd0: digit_segs = 7'b1000000; 4'd1: digit_segs = 7'b1111001;
      4'd2: digit_segs = 7'b0100100; 4'd3: digit_segs = 7'b0110000;
      4'd4: digit_segs = 7'b0011001; 4'd5: digit_segs = 7'b0010010;
      4'd6: digit_segs = 7'b0000010; 4'd7: digit_segs = 7'b1111000;
      4'd8: digit_segs = 7'b0000000; default: digit_segs = 7'b0010000;   // 9
    endcase
  endfunction
  localparam logic [6:0] BLANK = 7'b1111111;
  localparam logic [6:0] MINUS = 7'b0111111;

  // a number digit is shown if it, or any digit to its left, is non-zero,
  // or if it must always be shown (digit 0; digit 1 for angles)
  logic [3:0] show_digit;
  assign show_digit[3] = bcd[15:12] != 0;
  assign show_digit[2] = show_digit[3] || bcd[11:8] != 0;
  assign show_digit[1] = show_digit[2] || bcd[7:4]  != 0 || angle_shown;
  assign show_digit[0] = 1'b1;

  // where the minus sign goes: just left of the leftmost shown digit
  logic [2:0] minus_pos;
  assign minus_pos = show_digit[3] ? 3'd4 : show_digit[2] ? 3'd3 : show_digit[1] ? 3'd2 : 3'd1;

  // ---------------------------------------------------------------- scan the digits
  localparam int SLOT = CLK_HZ / 8000;     // 8 digits x 1 kHz
  logic [$clog2(SLOT)-1:0] slot_cnt;
  logic [2:0]              digit;
  always_ff @(posedge clk) begin
    if (reset) begin slot_cnt <= '0; digit <= '0; end
    else if (slot_cnt == SLOT - 1) begin slot_cnt <= '0; digit <= digit + 1'b1; end
    else slot_cnt <= slot_cnt + 1'b1;
  end

  always_comb begin
    an  = ~(8'b1 << digit);
    dp  = 1'b1;
    seg = BLANK;
    case (digit)
      3'd7: seg = letter_shown;
      3'd3: seg = show_digit[3] ? digit_segs(bcd[15:12]) : BLANK;
      3'd2: seg = show_digit[2] ? digit_segs(bcd[11:8])  : BLANK;
      3'd1: begin
        seg = show_digit[1] ? digit_segs(bcd[7:4]) : BLANK;
        dp  = !angle_shown;                // decimal point before the tenths digit
      end
      3'd0: seg = digit_segs(bcd[3:0]);
      default: seg = BLANK;
    endcase
    if (neg_shown && digit == minus_pos) seg = MINUS;
  end
endmodule
