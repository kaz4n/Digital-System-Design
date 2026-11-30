// ============================================================================
// i2c_slave_model: SIMULATION ONLY model of a simple I2C register device
// (behaves like the MPU6050 / QMC5883L / HMC5883L register interface):
//   write: START addr+W reg data data ... STOP      (register pointer auto-increments)
//   read : START addr+W reg  START addr+R data... STOP
// The testbench fills / checks `regs` directly.
// ============================================================================
module i2c_slave_model #(
    parameter logic [6:0] ADDR = 7'h68
) (
    input  logic scl,
    input  logic sda,
    output logic sda_low       // 1 = this device pulls SDA low
);
  logic [7:0] regs [256];
  logic [7:0] ptr;

  typedef enum { M_IDLE, M_ADDR, M_REG, M_WDATA, M_SEND } mode_t;
  mode_t mode = M_IDLE;

  logic [7:0] shreg, tx;
  int         bitcnt  = 0;
  bit         sampled = 0;
  bit         acked   = 0;
  bit         rw      = 0;
  bit         master_ack = 0;

  initial begin
    sda_low = 1'b0;
    for (int i = 0; i < 256; i++) regs[i] = 8'h00;
    ptr = 8'h00;
  end

  // START: SDA falls while SCL is high
  always @(negedge sda) if (scl === 1'b1) begin
    mode = M_ADDR; bitcnt = 0; sampled = 0; sda_low = 1'b0;
  end

  // STOP: SDA rises while SCL is high
  always @(posedge sda) if (scl === 1'b1) begin
    mode = M_IDLE; sda_low = 1'b0;
  end

  // sample on rising SCL
  always @(posedge scl) if (mode != M_IDLE) begin
    sampled = 1;
    if (bitcnt < 8) begin
      if (mode != M_SEND) shreg = {shreg[6:0], sda};
    end else if (mode == M_SEND) begin
      master_ack = (sda === 1'b0);
    end
  end

  // change SDA on falling SCL
  always @(negedge scl) if (mode != M_IDLE && sampled) begin
    sampled = 0;
    if (bitcnt < 7) begin
      bitcnt++;
      sda_low = (mode == M_SEND) ? ~tx[7 - bitcnt] : 1'b0;
    end else if (bitcnt == 7) begin
      // whole byte done -> ACK bit
      bitcnt = 8;
      acked  = 1;
      case (mode)
        M_ADDR : begin acked = (shreg[7:1] == ADDR); rw = shreg[0]; end
        M_REG  : ptr = shreg;
        M_WDATA: begin regs[ptr] = shreg; ptr++; end
        default: ;
      endcase
      sda_low = (mode == M_SEND) ? 1'b0 : acked;   // ACK = pull low
    end else begin
      // ACK bit done -> next byte
      bitcnt = 0;
      case (mode)
        M_ADDR: begin
          if (!acked)  begin mode = M_IDLE; sda_low = 1'b0; end
          else if (rw) begin mode = M_SEND; tx = regs[ptr]; ptr++; sda_low = ~tx[7]; end
          else         begin mode = M_REG;  sda_low = 1'b0; end
        end
        M_REG  : begin mode = M_WDATA; sda_low = 1'b0; end
        M_WDATA: sda_low = 1'b0;
        M_SEND : begin
          if (master_ack) begin tx = regs[ptr]; ptr++; sda_low = ~tx[7]; end
          else            begin mode = M_IDLE; sda_low = 1'b0; end
        end
        default: sda_low = 1'b0;
      endcase
    end
  end
endmodule
