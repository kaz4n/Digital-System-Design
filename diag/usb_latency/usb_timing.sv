// Diagnostic tap. The normal FPGA-to-Nano telemetry path runs independently.
// Host sends A5, sequence low, sequence high, XOR of all three, 115200 8N1.
// Ten-byte response: 'U','T',valid,lo,hi,elapsed_ticks (little endian), XOR.
module usb_timing (
    input logic clk, reset, rx, sample_valid, frame_tick, healthy,
    input logic [15:0] frame_id,
    output logic tx
);
  localparam int BIT_CLKS = 217; // 25 MHz / 115200 rounded
  logic [31:0] ticks, sample_ticks, stamps[0:63];
  logic [15:0] ids[0:63];
  logic [63:0] valid_slot;
  logic seen_sample;
  always_ff @(posedge clk) begin
    if (reset) begin
      ticks <= 0; sample_ticks <= 0; seen_sample <= 0; valid_slot <= 0;
    end else begin
      ticks <= ticks + 1;
      if (sample_valid) begin sample_ticks <= ticks; seen_sample <= 1; end
      if (frame_tick) begin
        stamps[frame_id[5:0]] <= sample_ticks;
        ids[frame_id[5:0]] <= frame_id;
        valid_slot[frame_id[5:0]] <= seen_sample && healthy && ticks-sample_ticks < 50000;
      end
    end
  end

  (* ASYNC_REG = "TRUE" *) logic [1:0] sync_rx;
  logic receiving, byte_valid;
  logic [3:0] bit_num;
  logic [7:0] delay_count, byte_data;
  always_ff @(posedge clk) begin
    sync_rx <= {sync_rx[0],rx};
    byte_valid <= 0;
    if (reset) begin sync_rx <= '1; receiving <= 0; end
    else if (!receiving) begin
      if (!sync_rx[1]) begin receiving <= 1; bit_num <= 0; delay_count <= BIT_CLKS/2; end
    end else if (delay_count != 0) delay_count <= delay_count - 1'b1;
    else begin
      delay_count <= BIT_CLKS-1;
      bit_num <= bit_num + 1'b1;
      if (bit_num == 0 && sync_rx[1]) receiving <= 0;
      if (bit_num >= 1 && bit_num <= 8) byte_data[bit_num-1] <= sync_rx[1];
      if (bit_num == 9) begin byte_valid <= sync_rx[1]; receiving <= 0; end
    end
  end

  logic [1:0] phase;
  logic [15:0] wanted;
  wire [5:0] slot = wanted[5:0];
  wire [7:0] ok = {7'd0, valid_slot[slot] && ids[slot] == wanted};
  wire [31:0] elapsed = ticks - stamps[slot];
  wire [7:0] checksum = 8'h55 ^ 8'h54 ^ ok ^ wanted[7:0] ^ wanted[15:8]
                        ^ elapsed[7:0] ^ elapsed[15:8] ^ elapsed[23:16] ^ elapsed[31:24];
  logic [79:0] reply;
  logic [3:0] left;
  logic ready;
  uart_transmitter #(.CLK_HZ(25000000),.BAUD(115200)) reply_tx (
    .clk,.reset,.data(reply[7:0]),.valid(left!=0),.ready,.tx);
  always_ff @(posedge clk) begin
    if (reset) begin phase <= 0; left <= 0; end
    else begin
      if (left != 0 && ready) begin reply <= reply >> 8; left <= left-1'b1; end
      if (byte_valid) case (phase)
        0: if (byte_data == 8'hA5) phase <= 1;
        1: begin wanted[7:0] <= byte_data; phase <= 2; end
        2: begin wanted[15:8] <= byte_data; phase <= 3; end
        3: begin
          phase <= 0;
          if (left == 0 && byte_data == (8'hA5 ^ wanted[7:0] ^ wanted[15:8])) begin
            reply <= {checksum,elapsed,wanted,ok,8'h54,8'h55};
            left <= 10;
          end
        end
      endcase
    end
  end
endmodule
