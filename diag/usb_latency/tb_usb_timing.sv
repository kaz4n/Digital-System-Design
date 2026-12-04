`timescale 1ns/1ps
module tb_usb_timing;
  logic clk=0, reset=1, rx=1, sample_valid=0, frame_tick=0, healthy=1;
  logic [15:0] frame_id=0;
  wire tx;
  always #20 clk=~clk;
  usb_timing dut(.*);
  localparam integer BIT_NS=8680;
  integer start_cycle,marker_cycle;
  task automatic send_byte(input logic [7:0] v);
    rx=0; #(BIT_NS);
    for(int j=0;j<8;j++) begin rx=v[j]; #(BIT_NS); end
    rx=1; #(BIT_NS);
  endtask
  task automatic receive_byte(output logic [7:0] v);
    @(negedge tx); #(BIT_NS*3/2);
    for(int j=0;j<8;j++) begin v[j]=tx; #(BIT_NS); end
    if (!tx) $fatal(1,"bad stop");
  endtask
  task automatic frame(input logic [15:0] seq);
    @(negedge clk); sample_valid=1;
    @(negedge clk); sample_valid=0;
    repeat(56) @(negedge clk);
    frame_id=seq;frame_tick=1;
    @(negedge clk);frame_tick=0;
  endtask
  task automatic ask(input logic [15:0] seq,input bit expected_valid);
    logic [7:0] r[0:9];
    logic [7:0] cs;
    integer measured;
    cs=0;
    fork
      begin
        send_byte('hA5);send_byte(seq[7:0]);send_byte(seq[15:8]);
        send_byte(8'hA5^seq[7:0]^seq[15:8]);
      end
      begin
        for (int i=0;i<10;i++) begin receive_byte(r[i]); cs^=r[i]; end
      end
    join
    if ({r[0],r[1]}!=16'h5554 || {r[4],r[3]}!=seq || r[2]!=={7'd0,expected_valid} || (expected_valid && cs!==0)) $fatal(1,"invalid reply");
    measured={r[8],r[7],r[6],r[5]};
    if(expected_valid && (measured<marker_cycle-start_cycle+8000 || measured>marker_cycle-start_cycle+9000)) $fatal(1,"elapsed %0d",measured);
  endtask
  initial begin
    repeat(6) @(negedge clk); reset=0;
    frame(16'hffff);start_cycle=dut.sample_ticks;
    frame(0);
    repeat(10000) @(negedge clk);
    marker_cycle=dut.ticks;
    ask(16'hffff,1);
    frame(63);ask(16'hffff,0);
    healthy=0;frame(64);ask(64,0);
    $display("PASS: tagged sample timing, rollover, overwritten tag, unhealthy frame and USB reply integrity");$finish;
  end
  initial begin #10ms; $fatal(1,"timeout");end
endmodule
