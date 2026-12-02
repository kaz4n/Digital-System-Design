#!/bin/bash
# Quick synthesis sanity check with Yosys (no Vivado needed): maps the whole
# design to Artix-7 cells and prints the resource usage.
#   bash sim/synth_check.sh
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/sim/build/synth"; mkdir -p "$OUT"; cd "$OUT"
cat > synth.ys <<YS
read_verilog -sv "$ROOT/fixed point/fixed_point_converter.sv" "$ROOT/fixed point/fp_mult.sv"
read_verilog -sv "$ROOT/UART Controller/uart_transmitter.sv" "$ROOT/UART Controller/UART_TX.sv" "$ROOT/UART Controller/UART_BAUD_GENERATOR_Simple.sv"
read_verilog -sv "$ROOT/I2C/i2c_master.sv" "$ROOT/I2C/sensor_reader.sv" "$ROOT/XADC/light_sensor.sv"
read_verilog -sv "$ROOT/Attitude/cordic_atan2.sv" "$ROOT/Attitude/attitude_filter.sv"
read_verilog -sv "$ROOT/Motor/attitude_controller.sv" "$ROOT/Telemetry/telemetry_framer.sv" "$ROOT/Display/seven_seg_display.sv"
read_verilog -sv "$ROOT/top/cubesat_core.sv" "$ROOT/top/top_cubesat.sv"
synth_xilinx -family xc7 -flatten -top top_cubesat
tee -o stat.txt stat
YS
yosys -q -l synth.log synth.ys > /dev/null
grep -E "cells|LUT|FD|CARRY|DSP|XADC" stat.txt
echo "full log: $OUT/synth.log"
