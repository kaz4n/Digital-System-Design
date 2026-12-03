// ============================================================================
// fault_monitor: cross-checks the sensors and decides what can be trusted.
//
// Evaluated once per IMU sample (sample_valid, 200 Hz) except the stale check.
//
//  flag          condition                                   policy (cubesat_core)
//  ------------  ------------------------------------------  -------------------------------
//  shake         |a| outside 0.60 .. 1.30 g                   accel correction skipped:
//                (our sensor reads 0.86 g at rest)            roll/pitch from the gyro only
//  acc_disagree  |acc_roll - roll| or |acc_pitch - pitch|     wheels off (attitude not
//                > DIS_HI for N_SET samples in a row,          trustworthy)
//                cleared after N_CLR samples < DIS_LO.
//                Not evaluated while shaking (then the
//                accelerometer is expected to disagree).
//  mag_fault     magnetometer did not ACK, or |m|^2 outside   yaw from the gyro only
//                1000 .. 5000 counts (lab: 2340; magnet/motor)
//  imu_fault     MPU did not ACK, or no new IMU sample for    wheels off
//                STALE_MS
//
// Fixed point: angles Q16.16 degrees; |a|^2 and |m|^2 are unsigned 32-bit sums
// of raw int16 squares (16384 = 1 g -> 1 g^2 = 268 435 456). No overflow:
// 3 * 32768^2 = 3.2e9 < 2^32.
// ============================================================================
module fault_monitor #(
    parameter int CLK_HZ   = 25_000_000,
    parameter int DIS_HI   = 10,                 // degrees
    parameter int DIS_LO   = 5,                  // degrees
    parameter int N_SET    = 40,                 // samples (200 ms at 200 Hz)
    parameter int N_CLR    = 40,
    // our MPU6500 reads |a| = 0.86 g at rest, so the band is not centred on 1 g
    parameter longint ACC_LO2 = 96_636_764,      // (0.60 g)^2
    parameter longint ACC_HI2 = 453_655_921,     // (1.30 g)^2
    // QMC5883P on our board: |m| ~ 2340 counts in the lab
    parameter longint MAG_LO2 = 1_000_000,       // |m| < 1000 counts: sensor broken / saturated
    parameter longint MAG_HI2 = 25_000_000,      // |m| > 5000 counts: magnet or motor nearby
    parameter int STALE_MS = 50
) (
    input  logic               clk, reset,
    input  logic               sample_valid,             // new raw IMU sample (sensor_reader)
    input  logic               att_valid,                // filter finished this sample
    input  logic signed [15:0] ax, ay, az, mx, my, mz,
    input  logic               mpu_ok, mag_ok,
    input  logic signed [31:0] roll, pitch, acc_roll, acc_pitch,   // Q16.16 deg
    output logic               shake, acc_disagree, mag_fault, imu_fault
);
  localparam logic signed [31:0] DEG180 = 32'sd180 <<< 16;
  localparam logic signed [31:0] DEG360 = 32'sd360 <<< 16;

  function automatic logic signed [31:0] wrap180(input logic signed [31:0] a);
    if (a > DEG180)        return a - DEG360;
    else if (a <= -DEG180) return a + DEG360;
    else                   return a;
  endfunction
  function automatic logic [31:0] abs32(input logic signed [31:0] a);
    return a[31] ? 32'(-a) : 32'(a);
  endfunction

  // ---------------------------------------------------------------- magnitudes (registered)
  logic [31:0] a2, m2;
  always_ff @(posedge clk) begin
    if (reset) begin a2 <= 32'd268_435_456; m2 <= 32'd25_000_000; end
    else if (sample_valid) begin
      a2 <= 32'(ax * ax) + 32'(ay * ay) + 32'(az * az);
      m2 <= 32'(mx * mx) + 32'(my * my) + 32'(mz * mz);
    end
  end

  // ---------------------------------------------------------------- angle disagreement
  logic [31:0] d_roll, d_pitch;
  logic        over_hi, under_lo;
  assign d_roll   = abs32(wrap180(acc_roll  - roll));
  assign d_pitch  = abs32(wrap180(acc_pitch - pitch));
  assign over_hi  = (d_roll > (32'(DIS_HI) << 16)) || (d_pitch > (32'(DIS_HI) << 16));
  assign under_lo = (d_roll < (32'(DIS_LO) << 16)) && (d_pitch < (32'(DIS_LO) << 16));

  localparam int CW = $clog2((N_SET > N_CLR ? N_SET : N_CLR) + 1);
  logic [CW-1:0] n_hi, n_lo;

  // ---------------------------------------------------------------- stale IMU
  localparam int STALE_CLKS = CLK_HZ / 1000 * STALE_MS;
  logic [$clog2(STALE_CLKS+1)-1:0] since;
  logic stale;
  assign stale = (since == $bits(since)'(STALE_CLKS));

  always_ff @(posedge clk) begin
    if (reset) begin
      shake <= 1'b0; acc_disagree <= 1'b0; mag_fault <= 1'b0; imu_fault <= 1'b0;
      n_hi <= '0; n_lo <= '0; since <= '0;
    end else begin
      // stale check runs every clock
      if (sample_valid) since <= '0;
      else if (!stale)  since <= since + 1'b1;
      imu_fault <= !mpu_ok || stale;

      if (sample_valid) begin
        shake     <= (64'(a2) < ACC_LO2) || (64'(a2) > ACC_HI2);
        mag_fault <= !mag_ok || (64'(m2) < MAG_LO2) || (64'(m2) > MAG_HI2);
      end

      if (att_valid) begin
        if (shake) begin                         // accelerometer unreliable: hold the flag as it is
          n_hi <= '0; n_lo <= '0;
        end else if (!acc_disagree) begin
          n_lo <= '0;
          if (over_hi) begin
            n_hi <= n_hi + 1'b1;
            if (n_hi == CW'(N_SET - 1)) begin acc_disagree <= 1'b1; n_hi <= '0; end
          end else n_hi <= '0;
        end else begin
          n_hi <= '0;
          if (under_lo) begin
            n_lo <= n_lo + 1'b1;
            if (n_lo == CW'(N_CLR - 1)) begin acc_disagree <= 1'b0; n_lo <= '0; end
          end else n_lo <= '0;
        end
      end
    end
  end
endmodule
