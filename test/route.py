"""Validate routed output against the Rev 4 Splash Kit schematic and SmartTime."""
from pathlib import Path
import re
import xml.etree.ElementTree as ET


if not __debug__:
    raise SystemExit('Run without -O or PYTHONOPTIMIZE so route checks are enabled.')

ROOT = Path(__file__).resolve().parents[1] / 'build/libero/designer/splash'


def report(suffix):
    return (ROOT / f'splash_{suffix}').read_text(errors='replace')


def resources(text, keys):
    for key in keys:
        match = re.search(rf'\| {key}\s+\|\s+(\d+)\s+\|', text)
        assert match, key
        print(key, match[1])


def verify():
    inputs = {'clk': 'H7', 'reset_n': 'N4'}
    inputs.update({f'buttons_n[{i}]': ball for i, ball in enumerate('L6 M7 K5 K4'.split())})
    outputs = {'tx': 'R4'}
    outputs.update({f'leds[{i}]': ball for i, ball in enumerate('P7 P8 N7 N8 N6 N5 M8 M9'.split())})
    pins = report('pinrpt_name.rpt')
    for port, ball in (inputs | outputs).items():
        direction = 'Input' if port in inputs else 'Output'
        pattern = rf'^{re.escape(port)}\s+{ball}\s+Yes\s+.*LVCMOS33\s+{direction}\b'
        assert re.search(pattern, pins, re.M), port
    assert report('routing_conflicts.rpt').strip() == 'ROUTING CONFLICTS'
    layout = report('layout_log.log')
    assert re.search(r'Locked\s+\|\s+15\s+\|\s+100.00%', layout)
    print('15 fixed pins match the board schematic')
    resources(layout, ['4LUT', 'DFF', 'Logic Element'])
    resources(report('compile_netlist_resources.rpt'), ['Math', 'uSRAM', 'LSRAM'])
    status = dict(line.split() for line in report('has_violations').splitlines() if line.strip())
    assert status['_timing_constraints_coverage'] == '100.00%'
    for corner in ['max', 'min']:
        assert status[f'_{corner}_timing_violations_multi_corner'] == 'met'
        tree = ET.fromstring(report(f'{corner}_timing_multi_corner.xml'))
        text = ' '.join(' '.join(tree.itertext()).split())
        match = re.search(r'sys_clk 20\.000 50\.000 ([-.\d]+) (\w+)', text)
        assert match and float(match[1]) >= 0, corner
        print(f'{corner} delay slack {match[1]} ns at {match[2]}')


if __name__ == '__main__':
    verify()
