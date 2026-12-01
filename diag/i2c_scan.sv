// ============================================================================
// i2c_scan: bring-up tool. Finds which Pmod JA pins carry an I2C device.
//
// Tries EVERY ordered pair (SCL pin, SDA pin) of the 8 JA signal pins and
// probes every 7-bit address 0x08..0x77 (START, address+write, read the ACK bit,
// STOP). It prints over the on-board USB-UART (115200 8N1, /dev/ttyUSB1):
//
//   LVL 11000000 PUL 01100000
//     LVL: idle level of JA1 JA2 JA3 JA4 JA7 JA8 JA9 JA10
//     PUL: 1 = the pin went back high within 3 us after being pulled low,
//          i.e. it has a real pull-up (a powered sensor breakout). 0 = floating.
//   HIT SCL=JA2 SDA=JA1 ADDR=68
//   END                 one full sweep done, then it starts again
//
// Only a few lines are printed per sweep, so it is easy to read.
// ============================================================================
module i2c_scan (
    input  logic       CLK100MHZ,
    input  logic       CPU_RESETN,
    inout  wire  [7:0] ja,            // JA1 JA2 JA3 JA4 JA7 JA8 JA9 JA10
    output logic       UART_RXD_OUT
);
  logic [1:0] rst_sync;
  always_ff @(posedge CLK100MHZ) rst_sync <= {rst_sync[0], ~CPU_RESETN};
  logic reset;
  assign reset = rst_sync[1];

  // ---- UART
  logic [7:0] tx_data;
  logic       tx_valid, tx_ready;
  uart_transmitter #(.CLK_HZ(100_000_000), .BAUD(115_200)) u_tx (
    .clk(CLK100MHZ), .reset, .data(tx_data), .valid(tx_valid), .ready(tx_ready), .tx(UART_RXD_OUT));

  // ---- open-drain pins
  logic [2:0] scl_sel, sda_sel;
  logic       scl_low, sda_low;
  logic [7:0] pin_low;
  logic       force_low;              // pull every pin low (pull-up test)
  always_comb
    for (int i = 0; i < 8; i++)
      pin_low[i] = force_low || (scl_low && scl_sel == 3'(i)) || (sda_low && sda_sel == 3'(i));
  genvar g;
  generate for (g = 0; g < 8; g++) begin : pins
    assign ja[g] = pin_low[g] ? 1'b0 : 1'bz;
  end endgenerate

  logic [7:0] ja_meta, ja_sync;
  always_ff @(posedge CLK100MHZ) begin ja_meta <= ja; ja_sync <= ja_meta; end

  // ---- bit-bang one probe, in "quarter bit" ticks (100 kHz -> 250 clocks)
  logic [7:0] tick_cnt;
  logic       tick;
  always_ff @(posedge CLK100MHZ) begin
    tick <= (tick_cnt == 8'd249);
    tick_cnt <= (tick_cnt == 8'd249) ? 8'd0 : tick_cnt + 1'b1;
  end

  logic [6:0] addr;
  logic [5:0] ph;               // 0..43
  logic       ack, idle_ok;           // idle_ok: both lines were high before the probe
  logic [7:0] bits;
  assign bits = {addr, 1'b0};   // address + write bit

  // what the lines do in each phase
  always_comb begin
    scl_low = 1'b0; sda_low = 1'b0;
    if (ph == 1) sda_low = 1'b1;                           // START: SDA falls while SCL high
    else if (ph == 2) begin scl_low = 1'b1; sda_low = 1'b1; end   // then SCL falls
    else if (ph >= 3 && ph <= 34) begin                    // 8 data bits, 4 ticks each
      logic [2:0] bi; logic [1:0] t;
      bi = 3'((ph - 6'd3) >> 2); t = 2'((ph - 6'd3) & 6'd3);
      sda_low = ~bits[7 - bi];
      scl_low = (t == 2'd0) || (t == 2'd3);
    end else if (ph >= 35 && ph <= 38) begin              // ACK bit: slave drives SDA
      scl_low = (ph == 35) || (ph == 38);
    end else if (ph == 39) begin scl_low = 1'b1; sda_low = 1'b1; end   // prepare STOP
    else if (ph == 40) sda_low = 1'b1;                     // SCL released
    else ;                                                 // 41+: both released
  end

  // ---- message sender
  logic [7:0] msg [0:63];
  logic [43:0] tr_sda, tr_scl;        // trace of one probe (bit = line level at the end of each tick)
  logic        tracing;
  logic [7:0] lvl, pul;
  logic [6:0] msg_len, msg_idx;
  function automatic logic [7:0] hex(input logic [3:0] n);
    hex = (n < 10) ? 8'd48 + 8'(n) : 8'd55 + 8'(n);
  endfunction
  // pin index 0..7 -> JA pin label: 1 2 3 4 7 8 9 A(=10)
  function automatic logic [7:0] pin_char(input logic [2:0] n);
    case (n)
      3'd0: pin_char = "1"; 3'd1: pin_char = "2"; 3'd2: pin_char = "3"; 3'd3: pin_char = "4";
      3'd4: pin_char = "7"; 3'd5: pin_char = "8"; 3'd6: pin_char = "9"; default: pin_char = "A";
    endcase
  endfunction

  typedef enum logic [2:0] { S_LVL, S_SEND, S_PROBE, S_NEXT, S_END, S_TRACE, S_TRSEND } st_t;
  st_t st, after_send;
  logic [31:0] gap;

  always_ff @(posedge CLK100MHZ) begin
    tx_valid <= 1'b0;
    if (reset) begin
      force_low <= 1'b0; tracing <= 1'b0;
      st <= S_LVL; scl_sel <= 0; sda_sel <= 0; addr <= 7'h08; ph <= 0;
      msg_idx <= 0; msg_len <= 0; gap <= 0; ack <= 0;
    end else case (st)
      S_LVL: begin                         // wait ~0.5 s, then test and print the pin levels
        gap <= gap + 1'b1;
        if (gap == 32'd49_990_000) lvl <= ja_sync;          // idle level
        force_low <= (gap >= 32'd49_990_100 && gap < 32'd49_990_600);   // 5 us low
        if (gap == 32'd49_990_900) pul <= ja_sync;          // 3 us after release
        if (gap == 32'd50_000_000) begin
          msg[0]<="L"; msg[1]<="V"; msg[2]<="L"; msg[3]<=" ";
          for (int i = 0; i < 8; i++) msg[4+i] <= lvl[i] ? "1" : "0";
          msg[12]<=" "; msg[13]<="P"; msg[14]<="U"; msg[15]<="L"; msg[16]<=" ";
          for (int i = 0; i < 8; i++) msg[17+i] <= pul[i] ? "1" : "0";
          msg[25] <= 8'd10; msg_len <= 26; msg_idx <= 0;
          after_send <= S_PROBE; st <= S_SEND; ph <= 0; gap <= 0;
          scl_sel <= 0; sda_sel <= 0; addr <= 7'h08;
        end
      end
      S_SEND: begin                        // send msg[0 .. msg_len-1], then go on
        if (msg_idx == msg_len) st <= after_send;
        else if (tx_ready && !tx_valid) begin
          tx_data <= msg[msg_idx]; tx_valid <= 1'b1; msg_idx <= msg_idx + 1'b1;
        end
      end
      S_PROBE: if (scl_sel == sda_sel) begin   // SCL and SDA cannot be the same pin
        st <= S_NEXT; ack <= 1'b0;
      end else if (tick) begin
        if (tracing) begin tr_sda[ph] <= ja_sync[sda_sel]; tr_scl[ph] <= ja_sync[scl_sel]; end
        if (ph == 0) idle_ok <= ja_sync[sda_sel] && ja_sync[scl_sel];   // floating / dead pins read 0: skip them
        if (ph == 37) ack <= idle_ok && !ja_sync[sda_sel];   // SCL is high: slave pulling SDA low = ACK
        if (ph == 43) st <= S_NEXT;
        else ph <= ph + 1'b1;
      end
      S_NEXT: if (tracing) begin
        st <= S_TRSEND; ph <= 0;
      end else begin
        ph <= 0; ack <= 1'b0;
        // advance to the next address / pin pair
        if (addr != 7'h77) addr <= addr + 1'b1;
        else begin
          addr <= 7'h08;
          if (sda_sel != 3'd7) sda_sel <= sda_sel + 1'b1;
          else begin
            sda_sel <= 0;
            if (scl_sel != 3'd7) scl_sel <= scl_sel + 1'b1;
            else st <= S_END;
          end
        end
        if (ack) begin                     // a device answered: report it
          msg[0]<="H"; msg[1]<="I"; msg[2]<="T"; msg[3]<=" ";
          msg[4]<="S"; msg[5]<="C"; msg[6]<="L"; msg[7]<="="; msg[8]<="J"; msg[9]<="A"; msg[10]<=pin_char(scl_sel);
          msg[11]<=" "; msg[12]<="S"; msg[13]<="D"; msg[14]<="A"; msg[15]<="="; msg[16]<="J"; msg[17]<="A"; msg[18]<=pin_char(sda_sel);
          msg[19]<=" "; msg[20]<=hex({1'b0, addr[6:4]}); msg[21]<=hex(addr[3:0]); msg[22]<=8'd10;
          msg_len <= 23; msg_idx <= 0; after_send <= (addr == 7'h77 && sda_sel == 3'd7 && scl_sel == 3'd7) ? S_END : S_PROBE;
          st <= S_SEND;
        end else if (!(addr == 7'h77 && sda_sel == 3'd7 && scl_sel == 3'd7)) st <= S_PROBE;
      end
      S_END: begin
        msg[0]<="E"; msg[1]<="N"; msg[2]<="D"; msg[3]<=8'd10; msg_len <= 4; msg_idx <= 0;
        after_send <= S_TRACE; st <= S_SEND; gap <= 0; ph <= 0;
      end
      S_TRACE: begin                       // one probe of 0x68, SCL = JA3, SDA = JA2, recorded
        tracing <= 1'b1; scl_sel <= 3'd2; sda_sel <= 3'd1; addr <= 7'h68; ph <= 0; st <= S_PROBE;
      end
      S_TRSEND: begin                      // print "SDA <44 levels>" then "SCL <44 levels>"
        if (!tracing) begin                // second half: SCL line
          msg[0]<="S"; msg[1]<="C"; msg[2]<="L"; msg[3]<=" ";
          for (int i = 0; i < 44; i++) msg[4+i] <= tr_scl[i] ? "1" : "0";
          msg[48] <= 8'd10; msg_len <= 49; msg_idx <= 0; after_send <= S_LVL; st <= S_SEND;
        end else begin
          msg[0]<="S"; msg[1]<="D"; msg[2]<="A"; msg[3]<=" ";
          for (int i = 0; i < 44; i++) msg[4+i] <= tr_sda[i] ? "1" : "0";
          msg[48] <= 8'd10; msg_len <= 49; msg_idx <= 0; after_send <= S_TRSEND; st <= S_SEND;
          tracing <= 1'b0;
        end
      end
      default: st <= S_LVL;
    endcase
  end
endmodule
