// show one value on the 8 digit 7-seg of Nexys A7. SW[15:13] choose the value, left digit show a letter
// 000 r roll, 001 P pitch, 010 Y yaw (deg, 0.1), 011 L light, 100 A wheel A, 101 b wheel B,
// 110 t target roll, 111 C compass (mag yaw)
// angles come Q9.7 (128 = 1 deg) and shown with 1 decimal. value refresh 4 times per second
// 8 digits share the segment lines (active low), we light one digit at a time at ~1 kHz each
module seven_seg_display #(
    parameter int CLK_HZ = 25_000_000
) (
    input  logic               clk, reset,
    input  logic [2:0]         sel,
    input  logic signed [15:0] roll_q7, pitch_q7, yaw_q7, target_roll_q7, mag_yaw_q7,
    input  logic [11:0]        light,
    input  logic signed [12:0] cmd_a, cmd_b,
    output logic [6:0]         seg,     // seg[0] = A ... seg[6] = G, active low
    output logic               dp,      // dp, active low
    output logic [7:0]         an       // digit enable, active low
);
  // pick the value
  logic signed [15:0] value;     // angle Q9.7 or normal integer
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

  // make it positive number
  // angle: tenths of degree = |q7|*10/128 (fits in 20 bit)
  logic        negative;
  logic [15:0] mag;
  logic [19:0] tenths;
  logic [13:0] number;           // 0 .. 9999
  assign negative = value < 0;
  assign mag      = negative ? 16'(-value) : 16'(value);
  assign tenths   = (20'(mag) * 20'd10) >> 7;
  assign number   = is_angle ? ((tenths > 9999) ? 14'd9999 : 14'(tenths))
                             : ((mag > 9999)    ? 14'd9999 : 14'(mag));

  // binary -> 4 decimal digits, "double dabble"
  // shift the bits one by one, before each shift add 3 to any digit that is 5 or more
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

  // latch 4 times per second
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
      if (show_cnt == 0 || sel != sel_prev) begin   // update at once if the switch change
        bcd          <= to_bcd(number);
        neg_shown    <= negative && (number != 0);
        angle_shown  <= is_angle;
        letter_shown <= letter;
      end
    end
  end

  // what each digit show
  // digit 7 = letter, 3..0 = number (leading zeros blank, for angle digit 1 always show with the point "0.5")
  // minus sign is just left of the number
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

  // digit is shown if it or any digit on its left is not zero, or if it must be always shown
  // (digit 0, and digit 1 for angles)
  logic [3:0] show_digit;
  assign show_digit[3] = bcd[15:12] != 0;
  assign show_digit[2] = show_digit[3] || bcd[11:8] != 0;
  assign show_digit[1] = show_digit[2] || bcd[7:4]  != 0 || angle_shown;
  assign show_digit[0] = 1'b1;

  // minus sign goes just left of the first shown digit
  logic [2:0] minus_pos;
  assign minus_pos = show_digit[3] ? 3'd4 : show_digit[2] ? 3'd3 : show_digit[1] ? 3'd2 : 3'd1;

  // scan the digits
  localparam int SLOT = CLK_HZ / 8000;     // 8 digits * 1 kHz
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
        dp  = !angle_shown;                // point before the tenths digit
      end
      3'd0: seg = digit_segs(bcd[3:0]);
      default: seg = BLANK;
    endcase
    if (neg_shown && digit == minus_pos) seg = MINUS;
  end
endmodule
