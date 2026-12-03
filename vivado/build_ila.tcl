# ============================================================================
# Debug build: the full CubeSat design plus an ILA (Vivado on-chip logic
# analyzer) on the timing-critical signals, for hardware timing evidence
# without an oscilloscope.
#   vivado -mode batch -source vivado/build_ila.tcl
#   vivado -mode batch -source vivado/ila_capture.tcl      (program + capture CSVs)
# Output: vivado/build_ila/top_cubesat_ila.bit + .ltx (probe file)
# ILA: 25 MHz system clock, 65536 samples = 2.62 ms window.
# ============================================================================
set root [file normalize [file join [file dirname [info script]] ..]]
set part [expr {[llength $argv] > 0 ? [lindex $argv 0] : "xc7a100tcsg324-1"}]
set out  "$root/vivado/build_ila"
file mkdir $out

# every RTL file except simulation, diagnostics and the step-1 top
set srcs {}
foreach f [glob "$root/*/*.sv"] {
  if {[string match "*/sim/*" $f] || [string match "*/diag/*" $f] || [string match "*top_step1.sv" $f]} continue
  lappend srcs $f
}
read_verilog -sv $srcs
read_xdc "$root/constraints/nexys_a7.xdc"
synth_design -top top_cubesat -part $part

# probe name -> net (first pattern that matches)
proc pick {patterns} {
  foreach p $patterns {
    set n [get_nets -quiet -hier -filter "NAME =~ $p"]
    if {[llength $n] > 0} { return [lindex [lsort $n] 0] }
  }
  puts "candidates: [lrange [lsort [get_nets -quiet -hier -filter {NAME =~ *valid* || NAME =~ *update* || NAME =~ *_low*}]] 0 60]"
  error "no net for $patterns"
}
# I2C: the T (tri-state) pin of the open-drain buffers = 1 when the FPGA releases the line,
# so for SCL (only the FPGA drives it) T is the SCL level; SDA level comes from the input buffer.
set probes [list \
  da2_sync_n  [pick {jc_da2_sync_n_OBUF}] \
  da2_sclk    [pick {jc_da2_sclk_OBUF}] \
  da2_dina    [pick {jc_da2_dina_OBUF}] \
  dac_pwm     [pick {jb_dac_pwm_OBUF jb_dac_led_OBUF}] \
  sample_valid [pick {*light_valid *u_light/sample_valid *u_ma/out_valid}] \
  dac_update  [pick {*dac_update *u_pwm/update}] \
  i2c_scl     [get_nets -of [get_pins -of [get_cells -hier -filter {REF_NAME =~ OBUFT* && NAME =~ *scl*}] -filter {REF_PIN_NAME == T}]] \
  i2c_sda_t   [get_nets -of [get_pins -of [get_cells -hier -filter {REF_NAME =~ IOBUF* && NAME =~ *sda*}] -filter {REF_PIN_NAME == T}]] \
  i2c_sda_in  [pick {ja_i2c_sda_IBUF *u_core/sda_in}] \
  uart_tx     [pick {ja_uart_tx_OBUF UART_RXD_OUT_OBUF}] \
  lat_strobe  [pick {ja_lat_strobe_OBUF}] ]

create_debug_core u_ila_0 ila
set_property C_DATA_DEPTH 65536 [get_debug_cores u_ila_0]
set_property C_TRIGIN_EN false [get_debug_cores u_ila_0]
set_property C_TRIGOUT_EN false [get_debug_cores u_ila_0]
set_property C_INPUT_PIPE_STAGES 0 [get_debug_cores u_ila_0]
set_property C_ADV_TRIGGER false [get_debug_cores u_ila_0]
set_property ALL_PROBE_SAME_MU true [get_debug_cores u_ila_0]
set_property ALL_PROBE_SAME_MU_CNT 1 [get_debug_cores u_ila_0]
set_property port_width 1 [get_debug_ports u_ila_0/clk]
connect_debug_port u_ila_0/clk [get_nets clk]

set i 0
foreach {name net} $probes {
  if {$i > 0} { create_debug_port u_ila_0 probe }
  set_property port_width 1 [get_debug_ports u_ila_0/probe$i]
  connect_debug_port u_ila_0/probe$i [get_nets $net]
  puts "ILA probe$i = $name ($net)"
  incr i
}

opt_design
place_design
route_design
report_timing_summary -file "$out/timing.rpt"
report_utilization    -file "$out/utilization.rpt"
write_bitstream -force "$out/top_cubesat_ila.bit"
write_debug_probes -force "$out/top_cubesat_ila.ltx"
puts "ILA build done: $out/top_cubesat_ila.bit"
