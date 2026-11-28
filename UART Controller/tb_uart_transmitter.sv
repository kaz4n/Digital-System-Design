`timescale 1ns/1ps
// ============================================================================
// Self-checking testbench for uart_transmitter
// (your baud generator + your uart_tx, wrapped in one module).
//
// What it does:
//   1. Sends N_BYTES test bytes into the transmitter using valid/ready.
//      Before each byte it waits a DIFFERENT number of clocks, so every byte
//      starts at a different point relative to the free-running baud tick.
//   2. A model of a real UART receiver (like the one inside the Arduino)
//      watches the tx line: it finds the falling edge of the start bit,
//      then samples the line in the MIDDLE of every bit.
//   3. It also measures how long the start bit really lasted.
//   4. Prints OK / ERROR per byte and PASS / FAIL at the end.
//
// Interface it expects (you write this wrapper):
//   module uart_transmitter #(parameter int CLK_HZ, parameter int BAUD) (
//     input  logic       clk, reset,   // reset is active-high
//     input  logic [7:0] data,
//     input  logic       valid,        // "I have a byte for you"
//     output logic       ready,        // "I can take a byte now"
//     output logic       tx            // serial line, idles high
//   );
// ============================================================================
module tb_uart_transmitter;

  localparam int CLK_HZ   = 100_000_000;     // Nexys A7 clock
  localparam int BAUD     = 115_200;
  localparam int BIT_CLKS = CLK_HZ / BAUD;   // 868 clocks per bit
  localparam int N_BYTES  = 12;

  logic       clk   = 1'b0;
  logic       reset = 1'b1;
  logic [7:0] data  = 8'h00;
  logic       valid = 1'b0;
  logic       ready;
  logic       tx;

  always #5 clk = ~clk;   // 10 ns period = 100 MHz

  uart_transmitter #(.CLK_HZ(CLK_HZ), .BAUD(BAUD)) dut (
    .clk  (clk),
    .reset(reset),
    .data (data),
    .valid(valid),
    .ready(ready),
    .tx   (tx)
  );

  // Most bytes have bit0 = 1 on purpose: then the start bit (0) is followed
  // by a 1, so we can measure exactly how long the start bit lasted.
  logic [7:0] test_bytes [N_BYTES] = '{
    8'h55, 8'hA5, 8'h01, 8'hFF, 8'h81, 8'h00,
    8'hAA, 8'h3C, 8'hC3, 8'h7F, 8'h80, 8'h0F
  };

  int rx_count = 0;
  int errors   = 0;

  // Waveform for GTKWave (open tb_uart_transmitter.vcd)
  initial begin
    $dumpfile("tb_uart_transmitter.vcd");
    $dumpvars(0, tb_uart_transmitter);
  end

  // --------------------------------------------------------------------------
  // SENDER: plays the role of your future "frame sender" / top-level logic.
  // Inputs are changed on the NEGATIVE clock edge so they are stable when the
  // DUT samples them on the positive edge (avoids simulation races).
  // --------------------------------------------------------------------------
  initial begin : sender
    repeat (10) @(negedge clk);
    reset = 1'b0;
    repeat (BIT_CLKS * 2) @(negedge clk);

    for (int i = 0; i < N_BYTES; i++) begin
      while (!ready) @(negedge clk);           // wait until transmitter is free
      repeat ((i * 137) % BIT_CLKS) @(negedge clk); // different idle gap each time
      data  = test_bytes[i];
      valid = 1'b1;
      @(negedge clk);                          // DUT takes the byte on the posedge in between
      valid = 1'b0;
      data  = ~test_bytes[i];                  // garbage: your uart_tx must have copied the byte
    end
  end

  // --------------------------------------------------------------------------
  // RECEIVER MODEL: what the Arduino's UART does in hardware.
  // Sampled on the negative edge, i.e. half a clock after the DUT changes tx.
  // --------------------------------------------------------------------------
  initial begin : receiver
    logic [7:0] got, expected;
    logic       start_mid, stop_bit;
    int         low_len;
    int         errors_before;
    bit         still_low;

    wait (reset == 1'b0);

    while (rx_count < N_BYTES) begin
      // 1) Wait for the line to go low = beginning of the start bit.
      @(negedge clk);
      while (tx !== 1'b0) @(negedge clk);

      // 2) Sample every clock for 9.5 bit times (up to the middle of the stop bit).
      low_len   = 1;
      still_low = 1;
      start_mid = 1'bx;
      stop_bit  = 1'bx;
      got       = 'x;
      for (int c = 1; c <= BIT_CLKS * 9 + BIT_CLKS / 2; c++) begin
        @(negedge clk);
        if (still_low) begin
          if (tx === 1'b0) low_len++;
          else             still_low = 0;
        end
        if (c == BIT_CLKS / 2) start_mid = tx;               // middle of start bit
        for (int k = 0; k < 8; k++)                          // middle of data bit k (LSB first)
          if (c == BIT_CLKS / 2 + (k + 1) * BIT_CLKS) got[k] = tx;
        if (c == BIT_CLKS / 2 + 9 * BIT_CLKS) stop_bit = tx; // middle of stop bit
      end

      // 3) Check what we got.
      expected    = test_bytes[rx_count];
      errors_before = errors;

      if (start_mid !== 1'b0) begin
        $display("ERROR byte %0d: line was not low in the MIDDLE of the start bit", rx_count);
        errors++;
      end
      if (expected[0] == 1'b1 && (low_len < BIT_CLKS - 4 || low_len > BIT_CLKS + 4)) begin
        $display("ERROR byte %0d: start bit lasted %0d clocks, expected about %0d",
                 rx_count, low_len, BIT_CLKS);
        errors++;
      end
      if (got !== expected) begin
        $display("ERROR byte %0d: received 0x%02h, expected 0x%02h", rx_count, got, expected);
        errors++;
      end
      if (stop_bit !== 1'b1) begin
        $display("ERROR byte %0d: stop bit was not high", rx_count);
        errors++;
      end
      if (errors == errors_before) begin
        if (expected[0]) $display("ok    byte %0d: 0x%02h  (start bit %0d clocks)", rx_count, got, low_len);
        else             $display("ok    byte %0d: 0x%02h", rx_count, got);
      end

      rx_count++;
    end

    $display("--------------------------------------------");
    if (errors == 0) $display("PASS: all %0d bytes received correctly", N_BYTES);
    else             $display("FAIL: %0d error(s)", errors);
    $display("--------------------------------------------");
    $finish;
  end

  // --------------------------------------------------------------------------
  // TIMEOUT: if something hangs (e.g. ready never goes high), stop anyway.
  // --------------------------------------------------------------------------
  initial begin : timeout
    repeat (BIT_CLKS * 12 * (N_BYTES + 4)) @(posedge clk);
    $display("FAIL: TIMEOUT after %0d bytes (is ready ever going high? is tx toggling?)", rx_count);
    $finish;
  end

endmodule
