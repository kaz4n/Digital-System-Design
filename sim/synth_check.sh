#!/bin/bash
# Map the final design to Artix-7 cells with Yosys and its read_slang frontend.
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/sim/build/synth"
mkdir -p "$OUT"
cd "$OUT"

# A Slang file list preserves paths such as "UART Controller" as one argument.
printf '"%s"\n' "$ROOT"/{Attitude,Control,DAC,Display,Filter,I2C,Motor,Telemetry,XADC,top}/*.sv \
    "$ROOT"/"fixed point"/*.sv "$ROOT"/"UART Controller"/*.sv > sources.f
XILINX_LIB="$(yosys-config --datdir)/xilinx"
printf '%s\n' "-v \"$XILINX_LIB/cells_xtra.v\"" "-v \"$XILINX_LIB/cells_sim.v\"" >> sources.f
cat > synth.ys <<'YS'
read_slang --allow-use-before-declare --blackboxed-module XADC --blackboxed-module BUFG --top top_cubesat -f sources.f
synth_xilinx -family xc7 -flatten -top top_cubesat
tee -o stat.txt stat
YS
yosys -q -l synth.log synth.ys
grep -E "cells|LUT|FD|CARRY|DSP|XADC" stat.txt
echo "Full log: $OUT/synth.log"
