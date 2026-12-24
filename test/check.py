"""Compare the HDL integrator with closed-form stopping trajectories."""
from collections import Counter
from pathlib import Path
import subprocess


if not __debug__:
    raise SystemExit('Run without -O or PYTHONOPTIMIZE so trajectory checks are enabled.')

ROOT = Path(__file__).resolve().parents[1]
NEVER = 255


def run_simulation(top, *files):
    output = ROOT / 'build' / f'{top}.vvp'
    output.parent.mkdir(exist_ok=True)
    subprocess.run(['iverilog', '-g2012', '-Wall', '-Wno-timescale', '-s', top,
                    '-o', str(output), *files], cwd=ROOT, check=True)
    return subprocess.check_output(['vvp', str(output)], cwd=ROOT, text=True)


def expected(speed, fault, when):
    # Distances use half mm. Sum travel analytically after each brake event.
    def gap(t, brake):
        elapsed = min(speed, max(0, t - brake))
        travel = 10 * speed * min(t, brake) + 5 * elapsed * (2 * speed - elapsed)
        return max(0, 12000 - travel)

    def finished(t, brake):
        return t >= brake + speed or gap(t, brake) == 0

    stop = 5 * speed**2
    stride = 10 * speed
    vote = guard = NEVER
    reason = votes = age = margin = latency = 0
    for t in range(160):
        if finished(t, vote) and finished(t, guard):
            triggered = fault and when < t
            return [t, fault if triggered else 0, when if triggered else NEVER,
                    vote, guard, reason, votes, age, margin, latency, gap(t, vote), gap(t, guard)]
        mode = fault if t >= when else 0
        reading = gap(t, vote)
        cached = gap(max(when - 1, 0), NEVER)
        shared = cached if mode >= 2 else reading
        first = cached if mode else reading
        decisions = [first > stop + stride + 40, shared > stop + stride + 20, shared > stop + stride]
        if sum(decisions) < 2 and vote == NEVER:
            vote = t
        if guard != NEVER or finished(t, guard):
            continue
        clearance = gap(t, guard) - stop
        margin = sum(1 << i for i in range(8) if clearance > stride * i)
        stale = t - when + 1 if mode >= 2 else 0
        if stale >= 3 or (mode != 3 and clearance <= stride) or vote == t:
            guard = t
            reason = mode if stale >= 3 else 1
            votes = sum(int(go) << (2 - i) for i, go in enumerate(decisions))
            age = stale
            latency = 1
    raise AssertionError('Reference model failed to terminate')


def check_shared_freezes(runs):
    # Keep the FPGA's brake tick fixed. Compare the remaining clearance
    # with the extra travel from each disturbance applied separately.
    unanimous = 0
    delayed = Counter()
    weaker = 0
    for speed, votes, margin, clearance in runs:
        unanimous += votes == 0b111
        for delay_ms in (0, 10, 25, 50, 100):
            # speed * delay_ms / 5 gives drift in half millimetres.
            delayed[delay_ms] += 5 * clearance <= speed * delay_ms
        # Margin bits predict positive clearance at multiples of 50 ms.
        for ticks in range(8):
            assert bool(margin & (1 << ticks)) == (clearance > ticks * 10 * speed)
        # Dropping deceleration from 2.0 to 1.8 m/s² adds 1/9 of the stop distance.
        weaker += 9 * clearance <= 5 * speed**2
    print(f'{unanimous} of {len(runs)} shared freezes through braking had three GO votes')
    print('extra coast (ms), projected contacts')
    for delay_ms, contacts in sorted(delayed.items()):
        print(delay_ms, contacts)
    print(f'{weaker} projected contacts at 1.8 m/s^2 with no extra coast')


def sweep():
    rows = run_simulation('sweep', 'rtl/braking_monitor.sv', 'rtl/approach.sv', 'test/sweep.sv')
    seen = set()
    outcomes = Counter()
    phases = Counter()
    healthy_brake = {}
    shared_freezes = []
    for line in rows.splitlines():
        if not line or not line[0].isdigit():
            continue
        speed, fault, when, *actual = map(int, line.split())
        case = speed, fault, when
        assert case not in seen
        seen.add(case)
        reference = expected(*case)
        assert actual == reference, (case, actual, reference)
        if fault == 0:
            healthy_brake[speed] = actual[4]
        elif actual[1] == 0:
            phases[fault, 'after finish'] += 1
        elif when > healthy_brake[speed]:
            phases[fault, 'after brake'] += 1
        else:
            phases[fault, 'through brake'] += 1
            if fault == 2:
                votes, margin, clearance = actual[6], actual[8], actual[-1]
                shared_freezes.append((speed, votes, margin, clearance))
        if fault <= 1:
            assert min(actual[-2:]) > 0, case
        if fault == 2:
            assert actual[-1] > 0, case
        outcomes[fault, actual[-2] == 0, actual[-1] == 0] += 1
    assert len(seen) == 21 * (1 + 3 * 131)
    print(f'{len(seen)} RTL trajectories matched the reference model')
    print('fault, injection relative to healthy run, cases')
    for key, count in sorted(phases.items()):
        print(*key, count)
    print('input fault, voter hit, protected hit, cases')
    for key, count in sorted(outcomes.items()):
        print(*key, count)
    check_shared_freezes(shared_freezes)


def board_test():
    serial = run_simulation('board_tb', 'rtl/braking_monitor.sv', 'rtl/approach.sv', 'rtl/report_tx.sv',
                            'rtl/splash.sv', 'test/board_tb.sv')
    frames = [line for line in serial.splitlines() if line.startswith('@')]
    scenarios = [(fault, 47) for fault in range(4)] + [(2, 48), (3, 48)] * 2
    assert len(frames) == len(scenarios)
    for (fault, when), frame in zip(scenarios, frames):
        payload = bytes.fromhex(frame[1:])
        assert len(payload) == 17 and payload[:3] == bytes([1, 20, fault])
        checksum = 0
        for byte in payload:
            checksum ^= byte
        assert checksum == 0, frame
        observed = [payload[4], payload[2], payload[3], *payload[5:12],
                    int.from_bytes(payload[12:14], 'big'), int.from_bytes(payload[14:16], 'big')]
        assert observed == expected(20, fault, when), frame
    print('Board controls and eight decoded serial records passed')


if __name__ == '__main__':
    run_simulation('monitor_tb', 'rtl/braking_monitor.sv', 'test/monitor_tb.sv')
    sweep()
    board_test()
