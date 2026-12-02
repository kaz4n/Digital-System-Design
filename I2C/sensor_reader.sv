// ============================================================================
// sensor_reader: talks to the MPU6050 (accel + gyro) and the magnetometer
// over ONE I2C bus, using i2c_master.
//
// After reset:
//   1. wait STARTUP_MS for the sensors to power up
//   2. init writes:  MPU6050 PWR_MGMT_1 (0x6B) = 0x00   wake up (it sleeps after power-on)
//                    MPU6050 CONFIG     (0x1A) = 0x03   digital low-pass filter ~44 Hz
//                    magnetometer: 2 setup writes (depends on MAG_TYPE)
//   3. forever, at SAMPLE_HZ:
//        read 14 bytes from MPU6050 starting at 0x3B (ACCEL_XOUT_H)
//        read  6 bytes from the magnetometer
//        pulse sample_valid with all values
//
// Magnetometer chips (set MAG_TYPE):
//   0 = QMC5883L  (address 0x0D, most "GY-271" boards sold today)
//   1 = HMC5883L  (address 0x1E, the original Honeywell chip)
//   2 = QMC5883P  (address 0x2C, newer QMC chip; our board has this one)
//
// One "transaction" = list of i2c_master commands:
//   register write: START, addr+W, reg, value, STOP
//   register read : START, addr+W, reg, START, addr+R, READ x N (ACK..., last NACK), STOP
// ============================================================================
module sensor_reader #(
    parameter int CLK_HZ     = 100_000_000,
    parameter int I2C_HZ     = 100_000,
    parameter int SAMPLE_HZ  = 200,
    parameter int STARTUP_MS = 100,
    parameter int MAG_TYPE   = 0
) (
    input  logic clk, reset,

    // I2C pins (open drain, see i2c_master)
    output logic scl_low,
    output logic sda_low,
    input  logic sda_in,

    // results, all signed 16-bit raw sensor counts
    output logic               sample_valid,   // 1-clock pulse, SAMPLE_HZ times per second
    output logic signed [15:0] ax, ay, az,     // accel: 16384 counts = 1 g  (±2 g range)
    output logic signed [15:0] gx, gy, gz,     // gyro : 131 counts = 1 deg/s (±250 deg/s range)
    output logic signed [15:0] temp,           // deg C = temp/340 + 36.53
    output logic signed [15:0] mx, my, mz,     // magnetometer, raw counts
    output logic               mpu_ok,         // MPU6050 answered (ACK) last time
    output logic               mag_ok          // magnetometer answered last time
);

  // ------------------------------------------------------------ constants
  localparam logic [6:0] MPU_ADDR = 7'h68;
  //                                         QMC5883L      HMC5883L      QMC5883P
  localparam logic [6:0] MAG_ADDR      = (MAG_TYPE == 0) ? 7'h0D : (MAG_TYPE == 1) ? 7'h1E : 7'h2C;

  // magnetometer setup writes and where its data starts
  //   QMC5883L: 0x0B = 0x01 set/reset period,      0x09 = 0x1D continuous 200 Hz 8 G
  //   HMC5883L: 0x00 = 0x18 75 Hz,                  0x02 = 0x00 continuous
  //   QMC5883P: 0x0B = 0x08 8 G range, set/reset on, 0x0A = 0xCF continuous 200 Hz
  localparam logic [7:0] MAG_INIT1_REG = (MAG_TYPE == 0) ? 8'h0B : (MAG_TYPE == 1) ? 8'h00 : 8'h0B;
  localparam logic [7:0] MAG_INIT1_VAL = (MAG_TYPE == 0) ? 8'h01 : (MAG_TYPE == 1) ? 8'h18 : 8'h08;
  localparam logic [7:0] MAG_INIT2_REG = (MAG_TYPE == 0) ? 8'h09 : (MAG_TYPE == 1) ? 8'h02 : 8'h0A;
  localparam logic [7:0] MAG_INIT2_VAL = (MAG_TYPE == 0) ? 8'h1D : (MAG_TYPE == 1) ? 8'h00 : 8'hCF;
  localparam logic [7:0] MAG_DATA_REG  = (MAG_TYPE == 0) ? 8'h00 : (MAG_TYPE == 1) ? 8'h03 : 8'h01;

  localparam logic [2:0] CMD_START = 3'd1;
  localparam logic [2:0] CMD_WRITE = 3'd2;
  localparam logic [2:0] CMD_READ  = 3'd3;
  localparam logic [2:0] CMD_STOP  = 3'd4;

  // ------------------------------------------------------------ i2c master
  logic [2:0] m_cmd;
  logic       m_valid, m_ready, m_done, m_ack, m_send_ack;
  logic [7:0] m_wr, m_rd;

  i2c_master #(.CLK_HZ(CLK_HZ), .I2C_HZ(I2C_HZ)) u_i2c (
    .clk(clk), .reset(reset),
    .cmd(m_cmd), .cmd_valid(m_valid), .ready(m_ready),
    .wr_byte(m_wr), .send_ack(m_send_ack),
    .done(m_done), .rd_byte(m_rd), .ack_received(m_ack),
    .scl_low(scl_low), .sda_low(sda_low), .sda_in(sda_in)
  );

  // ------------------------------------------------------------ sample timer
  localparam int SAMPLE_DIV  = CLK_HZ / SAMPLE_HZ;
  localparam int STARTUP_DIV = CLK_HZ / 1000 * STARTUP_MS;
  localparam int TIMER_W     = $clog2((SAMPLE_DIV > STARTUP_DIV ? SAMPLE_DIV : STARTUP_DIV) + 1);

  logic [TIMER_W-1:0] timer;

  // ------------------------------------------------------------ job list
  // A "job" is one whole I2C transaction.
  typedef enum logic [2:0] {
    JOB_MPU_WAKE, JOB_MPU_DLPF, JOB_MAG_INIT1, JOB_MAG_INIT2, JOB_MPU_READ, JOB_MAG_READ
  } job_t;
  job_t job;

  // what the current job does
  logic [6:0] j_addr;
  logic [7:0] j_reg, j_val;
  logic       j_read;
  logic [3:0] j_len;      // number of bytes to read

  always_comb begin
    j_addr = MPU_ADDR; j_reg = 8'h00; j_val = 8'h00; j_read = 1'b0; j_len = 4'd0;
    case (job)
      JOB_MPU_WAKE : begin j_addr = MPU_ADDR; j_reg = 8'h6B;          j_val = 8'h00;          end
      JOB_MPU_DLPF : begin j_addr = MPU_ADDR; j_reg = 8'h1A;          j_val = 8'h03;          end
      JOB_MAG_INIT1: begin j_addr = MAG_ADDR; j_reg = MAG_INIT1_REG;  j_val = MAG_INIT1_VAL;  end
      JOB_MAG_INIT2: begin j_addr = MAG_ADDR; j_reg = MAG_INIT2_REG;  j_val = MAG_INIT2_VAL;  end
      JOB_MPU_READ : begin j_addr = MPU_ADDR; j_reg = 8'h3B;          j_read = 1'b1; j_len = 4'd14; end
      JOB_MAG_READ : begin j_addr = MAG_ADDR; j_reg = MAG_DATA_REG;   j_read = 1'b1; j_len = 4'd6;  end
      default: ;
    endcase
  end

  // ------------------------------------------------------------ main FSM
  typedef enum logic [3:0] {
    S_STARTUP,      // power-up delay
    S_WAIT_TICK,    // wait for the next sample time
    S_START,        // START
    S_ADDR_W,       // address + write bit
    S_REG,          // register number
    S_VAL,          // value (register write only)
    S_RSTART,       // repeated START (read only)
    S_ADDR_R,       // address + read bit
    S_READ,         // read bytes
    S_STOP,         // STOP
    S_NEXT          // choose the next job
  } state_t;
  state_t state;

  logic       issued;           // command handed to i2c_master, waiting for done
  logic       addr_acked;       // did the device ACK its address in this job?
  logic [3:0] byte_idx;
  logic [7:0] buf_mem [14];     // bytes read in the current job

  // Issue one command and wait for it to finish.
  // (cmd is presented while !issued; when done arrives we move on.)
  always_comb begin
    m_valid    = 1'b0;
    m_cmd      = CMD_STOP;
    m_wr       = 8'h00;
    m_send_ack = 1'b0;
    if (!issued) begin
      case (state)
        S_START, S_RSTART: begin m_valid = 1'b1; m_cmd = CMD_START; end
        S_ADDR_W: begin m_valid = 1'b1; m_cmd = CMD_WRITE; m_wr = {j_addr, 1'b0}; end
        S_REG   : begin m_valid = 1'b1; m_cmd = CMD_WRITE; m_wr = j_reg; end
        S_VAL   : begin m_valid = 1'b1; m_cmd = CMD_WRITE; m_wr = j_val; end
        S_ADDR_R: begin m_valid = 1'b1; m_cmd = CMD_WRITE; m_wr = {j_addr, 1'b1}; end
        S_READ  : begin m_valid = 1'b1; m_cmd = CMD_READ;  m_send_ack = (byte_idx != j_len - 1); end
        S_STOP  : begin m_valid = 1'b1; m_cmd = CMD_STOP; end
        default: ;
      endcase
    end
  end

  always_ff @(posedge clk) begin
    if (reset) begin
      state        <= S_STARTUP;
      job          <= JOB_MPU_WAKE;
      timer        <= '0;
      issued       <= 1'b0;
      addr_acked   <= 1'b0;
      byte_idx     <= '0;
      sample_valid <= 1'b0;
      mpu_ok       <= 1'b0;
      mag_ok       <= 1'b0;
      {ax, ay, az, gx, gy, gz, temp, mx, my, mz} <= '0;
    end else begin
      sample_valid <= 1'b0;

      // free-running sample timer (also used for the startup delay)
      if (state == S_STARTUP) begin
        if (timer == STARTUP_DIV - 1) begin timer <= '0; state <= S_START; end
        else timer <= timer + 1'b1;
      end else begin
        if (timer == SAMPLE_DIV - 1) timer <= '0;
        else timer <= timer + 1'b1;
      end

      // command handshake bookkeeping
      if (m_valid && m_ready) issued <= 1'b1;

      if (state == S_WAIT_TICK) begin
        if (timer == SAMPLE_DIV - 1) begin
          job   <= JOB_MPU_READ;
          state <= S_START;
        end
      end else if (issued && m_done) begin
        issued <= 1'b0;
        case (state)
          S_START : state <= S_ADDR_W;
          S_ADDR_W: begin addr_acked <= m_ack; state <= m_ack ? S_REG : S_STOP; end
          S_REG   : state <= j_read ? S_RSTART : S_VAL;
          S_VAL   : state <= S_STOP;
          S_RSTART: state <= S_ADDR_R;
          S_ADDR_R: begin byte_idx <= '0; state <= m_ack ? S_READ : S_STOP; end
          S_READ  : begin
            buf_mem[byte_idx] <= m_rd;
            byte_idx <= byte_idx + 1'b1;
            if (byte_idx == j_len - 1) state <= S_STOP;
          end
          S_STOP  : state <= S_NEXT;
          default : state <= S_NEXT;
        endcase
      end

      if (state == S_NEXT) begin
        // remember whether each device is alive
        if (j_addr == MPU_ADDR) mpu_ok <= addr_acked;
        else                    mag_ok <= addr_acked;

        case (job)
          JOB_MPU_WAKE : begin job <= JOB_MPU_DLPF;  state <= S_START; end
          JOB_MPU_DLPF : begin job <= JOB_MAG_INIT1; state <= S_START; end
          JOB_MAG_INIT1: begin job <= JOB_MAG_INIT2; state <= S_START; end
          JOB_MAG_INIT2: begin state <= S_WAIT_TICK; end
          JOB_MPU_READ : begin
            if (addr_acked) begin
              // MPU6050 registers are big-endian: high byte first
              ax   <= {buf_mem[0],  buf_mem[1]};
              ay   <= {buf_mem[2],  buf_mem[3]};
              az   <= {buf_mem[4],  buf_mem[5]};
              temp <= {buf_mem[6],  buf_mem[7]};
              gx   <= {buf_mem[8],  buf_mem[9]};
              gy   <= {buf_mem[10], buf_mem[11]};
              gz   <= {buf_mem[12], buf_mem[13]};
            end
            job <= JOB_MAG_READ; state <= S_START;
          end
          JOB_MAG_READ : begin
            if (addr_acked) begin
              if (MAG_TYPE != 1) begin
                // QMC5883L / QMC5883P: X, Y, Z, little-endian (low byte first)
                mx <= {buf_mem[1], buf_mem[0]};
                my <= {buf_mem[3], buf_mem[2]};
                mz <= {buf_mem[5], buf_mem[4]};
              end else begin
                // HMC5883L: X, Z, Y, big-endian
                mx <= {buf_mem[0], buf_mem[1]};
                mz <= {buf_mem[2], buf_mem[3]};
                my <= {buf_mem[4], buf_mem[5]};
              end
            end
            sample_valid <= 1'b1;
            state <= S_WAIT_TICK;
          end
          default: begin job <= JOB_MPU_WAKE; state <= S_START; end
        endcase
      end
    end
  end

endmodule
