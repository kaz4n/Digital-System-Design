set image [file normalize [lindex $argv 0]]
if {![file exists $image]} {error "Missing bitstream $image"}
open_hw_manager
connect_hw_server
set targets [get_hw_targets -quiet]
if {[llength $targets] != 1} {error "Expected one attached JTAG target; found [llength $targets]"}
open_hw_target [lindex $targets 0]
set dev [get_hw_devices -quiet xc7a100t*]
if {[llength $dev] != 1} {error "Expected one Nexys A7-100T; found [llength $dev] matching devices"}
set_property PROGRAM.FILE $image $dev
set_property PROBES.FILE {} $dev
set_property FULL_PROBES.FILE {} $dev
program_hw_devices $dev
close_hw_manager
