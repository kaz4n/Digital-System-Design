"""Measure an upper bound from completed FPGA IMU read to full ESP32 USB line."""
import argparse
import csv
import json
from datetime import datetime
from functools import reduce
import operator
from pathlib import Path
import statistics
import struct
import time

import serial

COUNT = 100
STRIDE = 10
HERE = Path(__file__).resolve().parent

def xor(data):
    return reduce(operator.xor, data, 0)

def get_frame(port, deadline):
    while time.monotonic() < deadline:
        raw = port.read_until(b'\n', 256)
        if raw.startswith(b'F,') and raw.endswith(b'\n'):
            fields = raw.strip().split(b',')
            if len(fields) == 7 and all(f.isdigit() for f in fields[1:]):
                return [int(f) for f in fields[1:]]
    return None

def open_port(path, baud):
    p = serial.Serial(port=None, baudrate=baud, timeout=.08, write_timeout=.25, exclusive=True)
    p.port = path
    p.dtr = True   # Native CDC's connection flag is required for the Nano's prints.
    p.rts = False
    p.open()
    return p

def probe(fpga, seq):
    packet = b'\xa5' + struct.pack('<H',seq)
    fpga.write(packet + bytes([xor(packet)]))
    response = fpga.read(10)
    if len(response) != 10 or response[:2] != b'UT' or xor(response) or int.from_bytes(response[3:5],'little') != seq:
        raise RuntimeError(f'Missing or invalid FPGA timing reply for USB frame {seq}: {response.hex()}')
    if response[2] != 1:
        return None
    return int.from_bytes(response[5:9],'little')

def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--esp',default='/dev/ttyACM0')
    ap.add_argument('--fpga',default='/dev/ttyUSB1')
    ap.add_argument('--check-ports',action='store_true')
    args=ap.parse_args()
    with open_port(args.esp,115200) as esp, open_port(args.fpga,115200) as fpga:
        if args.check_ports:
            print('Nano and Nexys serial ports opened successfully.',flush=True)
            return
        fpga.reset_input_buffer()
        esp.reset_input_buffer()
        first=get_frame(esp,time.monotonic()+1.2)
        enabled=first is None
        rows=[]
        ticks_list=[]
        gaps=0
        path=HERE/('usb_latency_'+datetime.now().strftime('%Y%m%d_%H%M%S_%f')+'.csv')
        print('Capture:',path,flush=True)
        try:
            if enabled: esp.write(b'L')
            first=get_frame(esp,time.monotonic()+5)
            if first is None:
                raise RuntimeError('No complete F records on Nano USB. Check FPGA JA1 → Nano D0, common GND and whether Serial Monitor is closed.')
            last=first[0]
            next_index=0
            deadline=time.monotonic()+45
            with path.open('x',newline='') as out:
                writer=csv.writer(out)
                writer.writerow(['usb_frame_id','parser_us','fpga_valid','sample_to_host_ack_ticks_25MHz','upper_bound_ms'])
                while len(rows)<COUNT and time.monotonic()<deadline:
                    frame=get_frame(esp,deadline)
                    if frame is None: break
                    seq,parser_us=frame[:2]
                    delta=(seq-last)&0xffff
                    if delta!=1: gaps+=1
                    last=seq
                    next_index+=1
                    if next_index%STRIDE: continue
                    ticks=probe(fpga,seq)
                    ms=None if ticks is None else ticks/25000.0
                    writer.writerow([seq,parser_us,int(ticks is not None),ticks,ms]);out.flush()
                    rows.append(seq)
                    if ticks is not None: ticks_list.append(ticks)
        finally:
            if enabled: esp.write(b'L')
        print(f'{len(rows)} planned probes collected, {len(ticks_list)} matched healthy samples, {gaps} USB sequence discontinuities.')
        if ticks_list: print(f'Sample to return marker (upper bound): median {statistics.median(ticks_list)/25000:.4f} ms, max {max(ticks_list)/25000:.4f} ms.')
        established=len(ticks_list)==COUNT and not gaps and max(ticks_list)<250000
        summary = {
            'method': 'FPGA sample_valid to FPGA receipt of host acknowledgement after complete Nano USB serial line',
            'endpoint': 'conservative upper bound including laptop and return path',
            'csv': path.name, 'clock_hz': 25000000, 'target_ms': 10,
            'planned': COUNT, 'probed': len(rows), 'matched': len(ticks_list),
            'usb_sequence_discontinuities': gaps,
            'maximum_bound_ms': max(ticks_list)/25000.0 if ticks_list else None,
            'median_bound_ms': statistics.median(ticks_list)/25000.0 if ticks_list else None,
            'all_sampled_records_proven_under_target': established,
        }
        path.with_suffix('.json').write_text(json.dumps(summary,indent=2)+'\n')
        print(f'Below 10 ms on all {COUNT} sampled USB output records.' if established else 'The under-10-ms bound was not established for the full sample.')
        if not established: raise SystemExit(2)

if __name__=='__main__':
    main()
