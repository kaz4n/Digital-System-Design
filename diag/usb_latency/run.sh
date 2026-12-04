#!/bin/bash
set -eu
cd "$(dirname "$0")"
vivado="$(command -v vivado || echo "$HOME/amd/2025.2/Vivado/bin/vivado")"
for file in timing.bit restore.bit; do
    if [ ! -s "$file" ]; then echo "The timing build is incomplete. Missing $file."; exit 1; fi
done
python3 capture.py --check-ports
program() { "$vivado" -mode batch -nolog -nojournal -source program.tcl -tclargs "$1"; }
restore() {
    status=$?
    trap - EXIT
    echo "Restoring the submitted CubeSat bitstream..."
    if ! program restore.bit; then echo "Restore failed. Reconnect the Nexys and program restore.bit in Hardware Manager."; exit 1; fi
    exit "$status"
}
trap restore EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
program timing.bit
sleep 4
python3 capture.py
