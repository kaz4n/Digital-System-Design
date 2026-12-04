"""Build a measurement-only variant from the exact submitted archive."""
from pathlib import Path
from zipfile import ZipFile
import subprocess, tempfile, shutil, sys
here=Path(__file__).resolve().parent
if len(sys.argv) != 2:
    raise SystemExit('Usage: python3 build.py /path/to/CCEN408_Source.zip')
archive=Path(sys.argv[1]).resolve()
def patch(path, old, new):
    text=path.read_text()
    assert text.count(old)==1, (path,old)
    path.write_text(text.replace(old,new))
with tempfile.TemporaryDirectory(prefix='ccen-usb-build-') as temp:
    with ZipFile(archive) as z: z.extractall(temp)
    src=Path(temp)/'Source'
    top=src/'top/top_cubesat.sv'; core=src/'top/cubesat_core.sv'
    patch(core,'    output logic        lat_strobe,','''    output wire diag_sample, diag_frame, diag_healthy,
    output wire [15:0] diag_id,
    output logic        lat_strobe,''')
    patch(core,'endmodule','''  assign diag_sample = sample_valid;
  assign diag_frame = telem_tick;
  assign diag_id = frame_count;
  assign diag_healthy = mpu_ok && !imu_fault && !calibrating;
endmodule''')
    patch(top,'    output logic        UART_RXD_OUT,','    input wire UART_TXD_IN,\n    output logic        UART_RXD_OUT,')
    patch(top,'  logic scl_low,','  wire ds, df, dh; wire [15:0] fid;\n  logic scl_low,')
    patch(top,'    .lat_strobe(ja_lat_strobe),','    .diag_sample(ds), .diag_frame(df), .diag_healthy(dh), .diag_id(fid),\n    .lat_strobe(ja_lat_strobe),')
    patch(top,'  assign UART_RXD_OUT = uart_tx;', '''  usb_timing timer(.clk,.reset(rst_sync[1]),.rx(UART_TXD_IN),.sample_valid(ds),
                   .frame_tick(df),.healthy(dh),.frame_id(fid),.tx(UART_RXD_OUT));''')
    shutil.copyfile(here/'usb_timing.sv',src/'top/usb_timing.sv')
    patch(src/'vivado/build.tcl','"$root/top/top_cubesat.sv"','"$root/top/usb_timing.sv" "$root/top/top_cubesat.sv"')
    with (src/'constraints/nexys_a7.xdc').open('a') as f:
        f.write('\nset_property -dict {PACKAGE_PIN C4 IOSTANDARD LVCMOS33} [get_ports UART_TXD_IN]\n')
    vivado=shutil.which('vivado') or str(Path.home()/'amd/2025.2/Vivado/bin/vivado')
    with (here/'build.log').open('w') as log:
        subprocess.run([vivado,'-mode','batch','-source','vivado/build.tcl'],cwd=src,stdout=log,stderr=subprocess.STDOUT,check=True)
    run=src/'vivado/build_cubesat/cubesat.runs/impl_1'
    shutil.copyfile(run/'top_cubesat.bit',here/'timing.bit')
    shutil.copyfile(run/'top_cubesat_timing_summary_routed.rpt',here/'timing.rpt')
    shutil.copyfile(src/'bitstream/top_cubesat.bit',here/'restore.bit')
