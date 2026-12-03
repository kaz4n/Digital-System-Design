# ============================================================================
# Build the bitstream from the command line (Ubuntu or Windows):
#   vivado -mode batch -source vivado/build.tcl                       # whole CubeSat design
#   vivado -mode batch -source vivado/build.tcl -tclargs step1        # Step 1 UART link test
#   vivado -mode batch -source vivado/build.tcl -tclargs cubesat xc7a50ticsg324-1L   # Nexys A7-50T
# Result: vivado/build_<design>/<design>.runs/impl_1/<top>.bit
# Or open the project in the GUI afterwards: vivado vivado/build_<design>/<design>.xpr
# ============================================================================
set root   [file normalize [file join [file dirname [info script]] ..]]
set design [expr {[llength $argv] > 0 ? [lindex $argv 0] : "cubesat"}]
set part   [expr {[llength $argv] > 1 ? [lindex $argv 1] : "xc7a100tcsg324-1"}]

set uart [list \
  "$root/UART Controller/UART_BAUD_GENERATOR_Simple.sv" \
  "$root/UART Controller/UART_TX.sv" \
  "$root/UART Controller/uart_transmitter.sv"]

if {$design eq "step1"} {
  set top   top_step1
  set srcs  [concat $uart [list "$root/top/top_step1.sv"]]
  set xdc   "$root/constraints/nexys_a7_step1.xdc"
} else {
  set top   top_cubesat
  set srcs  [concat $uart [list \
    "$root/fixed point/fixed_point_converter.sv" \
    "$root/fixed point/fp_mult.sv" \
    "$root/I2C/i2c_master.sv" \
    "$root/I2C/sensor_reader.sv" \
    "$root/XADC/xadc_reader.sv" \
    "$root/XADC/light_sensor.sv" \
    "$root/Filter/moving_average.sv" \
    "$root/Control/hysteresis_fsm.sv" \
    "$root/Control/debounce.sv" \
    "$root/Control/rate_counter.sv" \
    "$root/DAC/dac_source.sv" \
    "$root/DAC/pwm_dac.sv" \
    "$root/DAC/da2_driver.sv" \
    "$root/DAC/dac_monitor.sv" \
    "$root/Attitude/cordic_atan2.sv" \
    "$root/Attitude/attitude_filter.sv" \
    "$root/Attitude/fault_monitor.sv" \
    "$root/Motor/attitude_controller.sv" \
    "$root/Telemetry/telemetry_framer.sv" \
    "$root/Display/seven_seg_display.sv" \
    "$root/top/cubesat_core.sv" \
    "$root/top/top_cubesat.sv"]]
  set xdc   "$root/constraints/nexys_a7.xdc"
}

create_project $design "$root/vivado/build_$design" -part $part -force
add_files -norecurse $srcs
add_files -fileset constrs_1 -norecurse $xdc
set_property top $top [current_fileset]
update_compile_order -fileset sources_1

launch_runs impl_1 -to_step write_bitstream -jobs 4
wait_on_run impl_1
puts "Bitstream: [get_property DIRECTORY [get_runs impl_1]]/$top.bit"
