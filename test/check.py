"""Compare the HDL integrator with closed-form stopping trajectories."""
from collections import Counter
from pathlib import Path
import subprocess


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


def sweep():
    rows = run_simulation('sweep', 'rtl/approach.v', 'test/sweep.sv')
    seen = set()
    outcomes = Counter()
    for line in rows.splitlines():
        if not line or not line[0].isdigit():
            continue
        speed, fault, when, *actual = map(int, line.split())
        case = speed, fault, when
        assert case not in seen
        seen.add(case)
        reference = expected(*case)
        assert actual == reference, (case, actual, reference)
        if fault <= 1:
            assert min(actual[-2:]) > 0, case
        if fault == 2:
            assert actual[-1] > 0, case
        outcomes[fault, actual[-2] == 0, actual[-1] == 0] += 1
    assert len(seen) == 21 * (1 + 3 * 131)
    print(f'{len(seen)} RTL trajectories matched the reference model')
    print('input fault, voter hit, protected hit, cases')
    for key, count in sorted(outcomes.items()):
        print(*key, count)


if __name__ == '__main__':
    sweep()
