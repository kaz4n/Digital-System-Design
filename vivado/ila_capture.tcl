# ============================================================================
# Program the ILA debug build and take three captures on the real board:
#   da2   trigger: DA2 SYNC falls            -> SPI frame, PWM, sample_valid, DAC updates
#   i2c   trigger: SDA pulled low while SCL is released (I2C START)
#   uart  trigger: latency strobe rises      -> start of a telemetry frame on UART TX
# Each capture is written as CSV to docs/evidence/ila/<name>.csv
#   vivado -mode batch -source vivado/ila_capture.tcl
# Render: python3 tools/ila_figures.py
# ============================================================================
set root [file normalize [file join [file dirname [info script]] ..]]
set bit  "$root/vivado/build_ila/top_cubesat_ila.bit"
set ltx  "$root/vivado/build_ila/top_cubesat_ila.ltx"
set out  "$root/docs/evidence/ila"
file mkdir $out

open_hw_manager
connect_hw_server
open_hw_target
# slower JTAG: the 64k-sample readback was intermittently corrupted at the default rate
catch { set_property PARAM.FREQUENCY 3000000 [current_hw_target]; close_hw_target; open_hw_target }
set dev [lindex [get_hw_devices xc7a100t*] 0]
current_hw_device $dev
set_property PROGRAM.FILE $bit $dev
set_property PROBES.FILE  $ltx $dev
set_property FULL_PROBES.FILE $ltx $dev
program_hw_devices $dev
refresh_hw_device $dev
after 3000

set ila [lindex [get_hw_ilas] 0]

proc probe {name} {
  return [get_hw_probes -of_objects [get_hw_ilas] -filter "NAME =~ *$name*"]
}

proc capture {ila name conds pos} {
  for {set try 1} {$try <= 3} {incr try} {
    if {![catch {capture_once $ila $name $conds $pos} err]} { return }
    puts "ILA capture $name attempt $try failed: $err"
  }
}
proc capture_once {ila name conds pos} {
  global out
  foreach p [get_hw_probes -of_objects $ila] { set_property TRIGGER_COMPARE_VALUE eq1'bX $p }
  foreach {p v} $conds { set_property TRIGGER_COMPARE_VALUE $v [probe $p] }
  set_property CONTROL.TRIGGER_CONDITION AND $ila
  set_property CONTROL.TRIGGER_POSITION $pos $ila
  set_property CONTROL.DATA_DEPTH 65536 $ila
  run_hw_ila $ila
  wait_on_hw_ila -timeout 1 $ila
  set data [upload_hw_ila_data $ila]
  write_hw_ila_data -force -csv_file "$out/$name.csv" $data
  puts "ILA capture $name -> $out/$name.csv"
}

if {[llength $argv] == 0 || [lsearch $argv da2] >= 0} { capture $ila da2  {da2_sync_n eq1'bF} 512 }
# I2C START: SDA (pad) falls while SCL (T pin of its buffer) is high
if {[llength $argv] == 0 || [lsearch $argv i2c] >= 0} { capture $ila i2c  {sda_IBUF eq1'bF scl eq1'b1} 512 }
if {[llength $argv] == 0 || [lsearch $argv uart] >= 0} { capture $ila uart {lat_strobe eq1'bR} 512 }
close_hw_target
puts "ILA captures done"
