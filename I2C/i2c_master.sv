// ============================================================================
// i2c_master: a simple byte-level I2C master (no clock stretching, one master).
//
// You give it ONE command at a time:
//   CMD_START : (repeated) start condition
//   CMD_WRITE : send wr_byte, then read the slave's ACK bit -> ack_received
//   CMD_READ  : read 8 bits -> rd_byte, then send ACK (send_ack=1) or NACK (0)
//   CMD_STOP  : stop condition, bus goes idle (SCL and SDA high)
//
// Handshake: a command is taken on the clock edge where cmd_valid && ready.
// `done` pulses for one clock when the command has finished.
//
// Every bit is split into 4 quarters (Q = CLK_HZ / (4*I2C_HZ) clocks each):
//
//   quarter:   0          1          2           3
//   SCL     :  low        high       high        low
//   SDA     :  set here   stable     sample here stable
//
// Open drain: the master never drives a '1'. It either pulls the line low
// (scl_low / sda_low = 1) or releases it and the pull-up resistor makes it 1.
// In the top level:  assign SDA = sda_low ? 1'b0 : 1'bz;
// ============================================================================
module i2c_master #(
    parameter int CLK_HZ = 100_000_000,
    parameter int I2C_HZ = 100_000
) (
    input  logic       clk, reset,

    input  logic [2:0] cmd,
    input  logic       cmd_valid,
    output logic       ready,
    input  logic [7:0] wr_byte,
    input  logic       send_ack,      // for CMD_READ: 1 = ACK (want more bytes), 0 = NACK (last byte)

    output logic       done,
    output logic [7:0] rd_byte,
    output logic       ack_received,  // for CMD_WRITE: 1 = slave answered ACK

    output logic       scl_low,       // 1 = pull SCL low
    output logic       sda_low,       // 1 = pull SDA low
    input  logic       sda_in         // what is really on the SDA wire
);

  localparam logic [2:0] CMD_START = 3'd1;
  localparam logic [2:0] CMD_WRITE = 3'd2;
  localparam logic [2:0] CMD_READ  = 3'd3;
  localparam logic [2:0] CMD_STOP  = 3'd4;

  localparam int Q = CLK_HZ / (4 * I2C_HZ);   // clocks per quarter bit

  // SDA comes from outside the FPGA: synchronise it (2 flip-flops).
  logic sda_meta, sda_sync;
  always_ff @(posedge clk) begin
    sda_meta <= sda_in;
    sda_sync <= sda_meta;
  end

  logic                 busy;
  logic [2:0]           op;          // command being executed
  logic [7:0]           shreg;       // byte being sent / received
  logic                 ack_out;     // ACK/NACK to send after a read
  logic [1:0]           quarter;     // 0..3 inside one bit
  logic [3:0]           bitn;        // 0..7 data bits, 8 = ACK bit
  logic [$clog2(Q)-1:0] qcnt;        // clock counter inside one quarter

  assign ready = !busy;

  always_ff @(posedge clk) begin
    if (reset) begin
      busy         <= 1'b0;
      op           <= 3'd0;
      shreg        <= 8'h00;
      ack_out      <= 1'b0;
      quarter      <= 2'd0;
      bitn         <= 4'd0;
      qcnt         <= '0;
      done         <= 1'b0;
      rd_byte      <= 8'h00;
      ack_received <= 1'b0;
      scl_low      <= 1'b0;    // bus idle: both lines released (high)
      sda_low      <= 1'b0;
    end else begin
      done <= 1'b0;

      if (!busy) begin
        // ------------------------------------------------ wait for a command
        if (cmd_valid) begin
          busy    <= 1'b1;
          op      <= cmd;
          shreg   <= wr_byte;
          ack_out <= send_ack;
          quarter <= 2'd0;
          bitn    <= 4'd0;
          qcnt    <= '0;
        end
      end else if (qcnt != Q - 1) begin
        qcnt <= qcnt + 1'b1;               // wait until the end of this quarter
      end else begin
        qcnt <= '0;

        // ------------------------------------------- what to do in each quarter
        case (op)
          CMD_START: case (quarter)
            2'd0: begin scl_low <= 1'b1; sda_low <= 1'b0; end  // SCL low, SDA high
            2'd1: begin scl_low <= 1'b0; end                   // SCL high
            2'd2: begin sda_low <= 1'b1; end                   // SDA falls while SCL high = START
            2'd3: begin scl_low <= 1'b1; end                   // SCL low, ready for data
          endcase

          CMD_STOP: case (quarter)
            2'd0: begin scl_low <= 1'b1; sda_low <= 1'b1; end  // SCL low, SDA low
            2'd1: begin scl_low <= 1'b0; end                   // SCL high
            2'd2: begin sda_low <= 1'b0; end                   // SDA rises while SCL high = STOP
            2'd3: ;                                            // bus idle
          endcase

          CMD_WRITE: case (quarter)
            2'd0: begin
              scl_low <= 1'b1;
              if (bitn < 8) sda_low <= ~shreg[7 - bitn];       // MSB first
              else          sda_low <= 1'b0;                   // release: slave sends ACK
            end
            2'd1: scl_low <= 1'b0;
            2'd2: if (bitn == 8) ack_received <= ~sda_sync;    // ACK = slave pulls SDA low
            2'd3: scl_low <= 1'b1;
          endcase

          CMD_READ: case (quarter)
            2'd0: begin
              scl_low <= 1'b1;
              if (bitn < 8) sda_low <= 1'b0;                   // release: slave sends data
              else          sda_low <= ack_out;                // we send ACK (low) or NACK (high)
            end
            2'd1: scl_low <= 1'b0;
            2'd2: if (bitn < 8) shreg <= {shreg[6:0], sda_sync};
            2'd3: begin
              scl_low <= 1'b1;
              if (bitn == 7) rd_byte <= shreg;
            end
          endcase

          default: ;
        endcase

        // ---------------------------------------------------- advance position
        quarter <= quarter + 1'b1;
        if (quarter == 2'd3) begin
          if ((op == CMD_WRITE || op == CMD_READ) && bitn != 8) begin
            bitn <= bitn + 1'b1;          // next bit
          end else begin
            busy <= 1'b0;                 // command finished
            done <= 1'b1;
          end
        end
      end
    end
  end

endmodule
