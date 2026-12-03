`timescale 1ns/1ps
// Testbench for telemetry_framer -> uart_transmitter.
// Captures bytes at the handshake and checks the frame format + CRC-8.
// CRC reference values come from tools/crc8.py (independent Python model):
//   frame 1 -> 0x8A, frame 2 -> 0xEA; and CRC-8("123456789") = 0xF4.
// Fault injection: inject_crc flips bit 0 of the first payload byte but keeps
// the CRC of the true data (so a receiver must reject it); inject_sync sends
// 0x54 instead of 0x55.
module tb_framer;
  logic clk = 0, reset = 1;
  always #5 clk = ~clk;

  localparam int N = 5;
  logic             send = 0, inj_crc = 0, inj_sync = 0;
  logic [N*16-1:0]  words;
  logic [7:0]       data;
  logic             valid, ready, busy, tx;

  telemetry_framer #(.N_WORDS(N)) dut (.clk, .reset, .send, .words, .inject_crc(inj_crc), .inject_sync(inj_sync),
                                       .data, .valid, .ready, .busy);
  uart_transmitter u_uart (.clk, .reset, .data, .valid, .ready, .tx);

  logic [7:0] got [$];
  always @(posedge clk) if (valid && ready) got.push_back(data);

  function automatic logic [7:0] crc8(input logic [7:0] crc, input logic [7:0] b);
    crc ^= b;
    for (int i = 0; i < 8; i++) crc = crc[7] ? ((crc << 1) ^ 8'h07) : (crc << 1);
    return crc;
  endfunction

  int errors = 0;
  // check a frame: sync, LEN, payload, CRC (computed here AND compared to the Python reference)
  task automatic check_frame(input logic [N*16-1:0] w, input logic [7:0] ref_crc, input bit corrupted, input bit bad_sync);
    logic [7:0] c, rx_crc;
    if (got.size() != 2*N + 4) begin $display("ERROR frame length %0d", got.size()); errors++; return; end
    if (got[0] != 8'hAA || got[1] != (bad_sync ? 8'h54 : 8'h55)) begin $display("ERROR sync bytes %h %h", got[0], got[1]); errors++; end
    if (got[2] != 2*N) begin $display("ERROR LEN %0d", got[2]); errors++; end
    c = crc8(8'h00, got[2]);
    rx_crc = crc8(8'h00, got[2]);
    for (int i = 0; i < 2*N; i++) begin
      logic [7:0] exp_b = w[i*8 +: 8] ^ ((corrupted && i == 0) ? 8'h01 : 8'h00);
      if (got[3+i] != exp_b) begin $display("ERROR payload byte %0d: %h vs %h", i, got[3+i], exp_b); errors++; end
      c      = crc8(c, w[i*8 +: 8]);      // CRC of the true data
      rx_crc = crc8(rx_crc, got[3+i]);    // what a receiver computes on the wire bytes
    end
    if (got[2*N+3] != c || c != ref_crc) begin
      $display("ERROR CRC sent %h, model %h, Python reference %h", got[2*N+3], c, ref_crc); errors++;
    end else if (!corrupted)
      $display("ok    frame of %0d bytes, CRC-8 %h = Python reference", got.size(), c);
    if (corrupted) begin
      if (rx_crc == got[2*N+3]) begin $display("ERROR corrupted frame would pass the CRC"); errors++; end
      else $display("ok    injected error: receiver CRC %h != sent %h -> frame rejected", rx_crc, got[2*N+3]);
    end
    if (!corrupted && rx_crc != got[2*N+3]) begin $display("ERROR receiver CRC mismatch on a good frame"); errors++; end
  endtask

  task automatic send_frame(input logic [N*16-1:0] w);
    got.delete();
    words = w;
    @(negedge clk); send = 1; @(negedge clk); send = 0;
    inj_crc = 0; inj_sync = 0;
    words = '0;                                   // changing input must not affect the frame
    @(negedge clk); send = 1; @(negedge clk); send = 0;   // send while busy: ignored
    wait (!busy); repeat (20000) @(posedge clk);  // let the UART finish the last byte
  endtask

  initial begin
    logic [N*16-1:0] w1, w2;
    logic [7:0] c;
    repeat (5) @(posedge clk); reset = 0;

    // CRC-8 check value of the standard
    c = 0; for (int i = 0; i < 9; i++) c = crc8(c, 8'h31 + 8'(i));
    if (c != 8'hF4) begin $display("ERROR crc8(123456789) = %h, expected F4", c); errors++; end
    else $display("ok    CRC-8 check value crc8(\"123456789\") = F4");

    w1 = {16'hFFFF, 16'h8000, 16'h0102, 16'hBEEF, 16'h1234};
    w2 = {16'd5, 16'd4, 16'd3, 16'd2, 16'd1};
    send_frame(w1); check_frame(w1, 8'h8A, 0, 0);
    send_frame(w2); check_frame(w2, 8'hEA, 0, 0);
    inj_crc = 1;  send_frame(w1); check_frame(w1, 8'h8A, 1, 0);
    send_frame(w1); check_frame(w1, 8'h8A, 0, 0);          // injection lasts one frame only
    inj_sync = 1; send_frame(w2); check_frame(w2, 8'hEA, 0, 1);
    $display("ok    inject_sync: second sync byte sent as 54");
    $display("--------------------------------------------");
    if (errors == 0) $display("PASS: telemetry_framer (CRC-8 + fault injection)");
    else             $display("FAIL: %0d error(s)", errors);
    $display("--------------------------------------------");
    $finish;
  end
  initial begin $dumpfile("tb_framer.vcd"); $dumpvars(0, tb_framer); end
endmodule
