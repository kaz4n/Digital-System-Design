`timescale 1ns/1ps
// Testbench for telemetry_framer -> uart_transmitter.
// Captures bytes at the handshake and checks the frame format + checksum.
module tb_framer;
  logic clk = 0, reset = 1;
  always #5 clk = ~clk;

  localparam int N = 5;
  logic             send = 0;
  logic [N*16-1:0]  words;
  logic [7:0]       data;
  logic             valid, ready, busy, tx;

  telemetry_framer #(.N_WORDS(N)) dut (.clk, .reset, .send, .words, .data, .valid, .ready, .busy);
  uart_transmitter u_uart (.clk, .reset, .data, .valid, .ready, .tx);

  logic [7:0] got [$];
  always @(posedge clk) if (valid && ready) got.push_back(data);

  int errors = 0;
  task automatic check_frame(input logic [N*16-1:0] w);
    logic [7:0] sum;
    if (got.size() != 2*N + 4) begin $display("ERROR frame length %0d", got.size()); errors++; return; end
    if (got[0] != 8'hAA || got[1] != 8'h55) begin $display("ERROR sync bytes %h %h", got[0], got[1]); errors++; end
    if (got[2] != 2*N) begin $display("ERROR LEN %0d", got[2]); errors++; end
    sum = got[2];
    for (int i = 0; i < 2*N; i++) begin
      if (got[3+i] != w[i*8 +: 8]) begin $display("ERROR payload byte %0d: %h vs %h", i, got[3+i], w[i*8 +: 8]); errors++; end
      sum += got[3+i];
    end
    if (got[2*N+3] != sum) begin $display("ERROR checksum %h vs %h", got[2*N+3], sum); errors++; end
    else $display("ok    frame of %0d bytes, checksum %h", got.size(), sum);
  endtask

  initial begin
    logic [N*16-1:0] w1;
    repeat (5) @(posedge clk); reset = 0;
    w1 = {16'hFFFF, 16'h8000, 16'h0102, 16'hBEEF, 16'h1234};
    words = w1;
    @(negedge clk); send = 1; @(negedge clk); send = 0;
    words = '0;                                   // changing input must not affect the frame
    @(negedge clk); send = 1; @(negedge clk); send = 0;   // send while busy: ignored
    wait (!busy); repeat (20000) @(posedge clk);  // let the UART finish the last byte
    check_frame(w1);
    got.delete();
    words = {16'd5, 16'd4, 16'd3, 16'd2, 16'd1};
    @(negedge clk); send = 1; @(negedge clk); send = 0;
    wait (!busy); repeat (20000) @(posedge clk);
    check_frame({16'd5, 16'd4, 16'd3, 16'd2, 16'd1});
    $display("--------------------------------------------");
    if (errors == 0) $display("PASS: telemetry_framer");
    else             $display("FAIL: %0d error(s)", errors);
    $display("--------------------------------------------");
    $finish;
  end
endmodule
