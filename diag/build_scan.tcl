# vivado -mode batch -source diag/build_scan.tcl -tclargs [pullup|nopullup]
set root [file normalize [file join [file dirname [info script]] ..]]
set mode [expr {[llength $argv] > 0 ? [lindex $argv 0] : "nopullup"}]
set d i2c_scan_$mode
set xdc "$root/vivado/$d.xdc"
set f [open "$root/diag/i2c_scan.xdc"]; set t [read $f]; close $f
set t [string map [list "PULLUP PULLUP_VAL" [expr {$mode eq "pullup" ? "PULLUP TRUE" : "PULLUP FALSE"}]] $t]
set f [open $xdc w]; puts $f $t; close $f
create_project $d "$root/vivado/build_$d" -part xc7a100tcsg324-1 -force
add_files -norecurse [list "$root/diag/i2c_scan.sv" \
  "$root/UART Controller/UART_BAUD_GENERATOR_Simple.sv" "$root/UART Controller/UART_TX.sv" \
  "$root/UART Controller/uart_transmitter.sv"]
add_files -fileset constrs_1 -norecurse $xdc
set_property top i2c_scan [current_fileset]
launch_runs impl_1 -to_step write_bitstream -jobs 4
wait_on_run impl_1
puts "Bitstream: [get_property DIRECTORY [get_runs impl_1]]/i2c_scan.bit"
