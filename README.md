# UNANIMOUS

UNANIMOUS is a PolarFire experiment for robotics students. It runs two simulated warehouse robots toward the same obstacle to show how three controllers can agree on an old distance reading.

```text
Shared freeze at tick 47, speed 2.0 m/s     remaining gap at rest
Voter         =====================================X   0 cm
Supervised    ===================================> |  10 cm
                                       obstacle at 6 m
```

## Run the simulation

Use Python 3.10 or newer and Icarus Verilog 12 with `iverilog` and `vvp` on PATH. Run from the repository root.

```sh
python test/check.py
```

The test compiles the RTL and compares its recorded decisions and final distances with an independent trajectory calculation. It checks 21 speeds from 1 to 3 m/s. Each speed has a control run and 131 injection times for each of three faults. Late injections include runs that have already finished. The plot uses the shared freeze case at speed 20 and tick 47 from this sweep.

## How it works

A model tick represents 50 ms. The controllers compare distance with the space needed to coast one tick and brake at 2 m/s². A, B and C keep an extra 20, 10 and 0 mm respectively. The voter brakes when at least two controllers request it. Each robot latches its first brake command.

A single fault freezes A. A shared freeze keeps delivering an old sample to all three controllers. The supervisor checks the protected robot's current simulated gap and counts ticks since the last new sample. After three stale ticks it brakes even if the vote is still GO. With raw sensor loss the supervisor also loses the distance check. The eight margin bits indicate positive clearance after zero through seven extra ticks of travel.

## Limits

Both paths share the clock and the motion model. The experiment assumes constant braking and straight travel. Contact counts as a collision. Losing the raw sensor near the braking boundary can leave too little time for the watchdog. The sweep reports those collisions. This is a simulation of control decisions, with no physical actuator or safety certification.

## Licence and credits

Copyright 2026 Sanjayks683. See [LICENSE](LICENSE). The test uses Icarus Verilog and Python's standard library.
