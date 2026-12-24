# UNANIMOUS

UNANIMOUS is a SystemVerilog experiment for robotics students that runs two simulated warehouse robots on a PolarFire Splash Kit. One trusts three controllers that see 140 cm of open aisle and vote GO, while the other brakes on a fresh reading of 110 cm.

![A shared freeze at 2 m/s sends the voting robot into the barrier. The supervised robot stops 10 cm clear.](web/replay.png)

## Replay a run

Choose **Compare the last 10 cm** in [the replay](web/index.html) to compare the two monitored runs on a single timeline. Jump between **Distance brake** and **Timeout brake** to see the one-tick difference. The offline comparison decodes two serial lines from the RTL testbench. The regression checks them byte for byte against fresh output.

For a live comparison, follow [the two-run preset](#the-last-10-cm) below. Read each result through **Read a PolarFire run** before starting the next run. Use USB for both or paste each line in order. Two matching records open the comparison automatically. The source label distinguishes RTL simulation, USB and imported records.

Open [web/index.html](web/index.html) locally and press **Replay incident**. Drag the timeline to see when the distance reading freezes. Compare the healthy feed, a single controller freeze, a shared freeze and raw sensor loss. The default run freezes the shared feed at tick 47, or 2.35 seconds.

At 2 m/s, compare shared freezes at 2.30, 2.35 and 2.40 seconds. The first trips the timeout, the second trips both checks, and the third trips only the distance limit. Switch to raw sensor loss at 2.40 seconds to see the watchdog run out of stopping room. The browser also offers 1.7 m/s to show how freezing just A can change the majority vote.

To replay a completed board run, open “Read a PolarFire run” in desktop Chrome or Edge and select FlashPro5 channel C. You can also paste a complete line from a serial terminal. The browser checks its format, XOR checksum and all recorded fields against the motion model. The record stores the braking decision and outcomes. The browser reconstructs intermediate positions.

## Run the simulation

Use Python 3.10 or newer and Icarus Verilog 12 with `iverilog` and `vvp` on PATH. Run from the repository root.

```sh
python test/check.py
node test/replay.js
```

The second command needs Node.js 18 or newer. It uses the compiled simulations from the first command to check the browser model, serial decoding and interrupted reads.

The Python test compiles the RTL and compares its recorded decisions and final distances with an independent trajectory calculation. It checks 21 speeds from 1 to 3 m/s. Each speed has a control run and 131 injection times for each of three faults. Late injections include runs that have already finished. The screenshot uses the shared freeze case at speed 20 and tick 47 from this sweep.

## Run on the Splash Kit

The target is the MPF300T-1FCG484E on the Rev 4 MPF300-SPLASH-KIT. Download `PF_INIT_MONITOR` 2.0.308 from the Libero IP Catalog into the local vault. The [PolarFire initialization monitor](https://onlinedocs.microchip.com/oxy/GUID-6B69C1E4-1100-489D-9E27-D277F569B7B8-en-US-15/GUID-53EDF4B4-960A-4CFD-B8DF-88B1E3BB09BB.html) holds the design in reset until device configuration completes. Reset release takes two clock edges. The Icarus testbench drives the status signal to test this sequence.

With licensed Libero SoC 2026.1 on PATH, run these commands from PowerShell in a clean checkout. The script stops after generating FPGA array data. Use Libero's Program Design flow to load the resulting project if the board is ready to be overwritten.

```powershell
libero.exe "SCRIPT:$PWD/board/build.tcl"
python test/route.py
```

With power off, check that J3 is open for the 1.0 V core supply. See the [Splash Kit user guide](https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/ProductDocuments/UserGuides/microsemi_polarfire_fpga_splash_kit_user_guide_ug0786_v4.pdf). Each 50 ms of motion takes 150 ms on the board.

### The last 10 cm

Press SW2 to reset. Both runs start at 2 m/s and freeze the shared reading at tick 48 (2.40 s). The preset schedules only the fault. The monitor decides when to brake. Each run takes about 10.5 seconds on the kit.

1. Hold SW4 and SW5, tap and release SW3, then release the other two buttons. Read the first serial record before restarting.
2. Once the first result is visible, tap SW3 alone. The raw distance now drops out at the same tick. Read the second record.
3. Press SW2 to cancel or reset. After the second result, another tap of SW3 starts a regular run.

| RTL simulation | Brake | Final clearance | LEDs lit |
| --- | ---: | ---: | --- |
| Raw distance available | 2.45 s | 10 cm | 8, 6, 5, 4, 1 |
| Raw distance lost | 2.50 s | 0 cm | 8, 7, 6, 5, 4, 2, 1 |

Both runs have three GO votes at braking. The last shared sample reads 130 cm. In the first run the raw path reaches 110 cm before the timeout. In the second run the monitor waits for the third stale tick. At 2 m/s those extra 50 ms cost 10 cm.

### Manual controls

Press SW2 to reset. Hold SW3 to cycle between LED1, LED2 and LED3 for 1, 2 and 3 m/s. Release to start. Press SW4 for one frozen controller, SW5 for a shared freeze or SW6 for raw sensor loss. A fault held when SW3 is released takes effect at tick zero, except for the SW4 + SW5 preset above. The first fault sticks. If several arrive together, SW6 takes priority over SW5, then SW4. A tap of SW3 restarts at the same speed.

During the approach, lit LEDs show feasible delays at the last braking decision. After the run, LED8 and LED7 mean contact for the voter and supervised robot respectively. LED6 through LED4 show GO votes at the first supervised brake. LED2 and LED1 encode the reason in binary (1 for distance or vote, 2 for stale shared data, 3 for raw loss). The reason gives timeouts priority when the distance check also triggers. The voting robot can hit the barrier without issuing a brake. Channel C repeats the last record at 115200 baud, 8N1. Keep the adapter connected to retain the record until restart or reset.

Pin assignments come from sheets 8, 10, 11 and 20 of the [Microchip Rev 4 schematic](https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/ProductDocuments/ReferenceManuals/POLARFIRE_SPLASH+KIT_REV-4_SCH_010423_01.pdf). The buttons pull low and the LEDs light high. Only R4 transmits to FTDI. The timing constraints exclude asynchronous external inputs and unclocked outputs. The 50 MHz clock drives all internal logic.

## How it works

A model tick represents 50 ms. The controllers compare distance with the space needed to coast one tick and brake at 2 m/s². A, B and C keep an extra 20, 10 and 0 mm respectively. The voter brakes when at least two controllers request it. Each robot latches its first brake command.

A single fault freezes A. A shared freeze keeps delivering an old sample to all three controllers. The separate braking monitor receives the shared sample ID, local tick, majority decision, braking limit, raw distance and a raw-valid bit. It subtracts the shared ID from the local tick to measure age. A changing distance with a repeated ID still triggers the watchdog. Repeated distances with fresh IDs pass the freshness check. After three stale ticks it brakes even if the vote is still GO. With raw sensor loss the supervisor also loses the distance check. The eight margin bits use the simulator's true position to predict positive clearance after zero through seven extra ticks of travel, including during raw sensor loss.

The FPGA registers the decision one 50 MHz cycle (20 ns) after a model tick. That interval excludes switch synchronization, 10 ms of debounce, the wait for a tick (up to 150 ms) and the three-sample timeout.

## Results

In the default replay, the last fresh sample came from 2.30 s. At 2.45 s the robot has traveled another 30 cm. Braking from 2 m/s needs 100 cm, leaving **10 cm of clearance**. One more 50 ms tick would use all of it.

The 8,274 runs in `python test/check.py` include 21 healthy runs. For each fault, 1,194 injections fall at or before the healthy braking tick, 399 arrive during braking and 1,158 miss the run entirely. The table counts only the first group. The two contact columns overlap when both robots hit.

| Injected fault | Voting robot contacts | Supervised robot contacts |
| --- | ---: | ---: |
| One controller freezes | 0 | 0 |
| Shared feed freezes | 1,194 | 0 |
| Raw sensor lost | 1,194 | 41 |

Of the 1,194 shared freezes, 1,193 produced three GO votes at the supervised brake. At 2.6 m/s with a freeze at tick 33, A voted STOP and the other two voted GO.

The smallest supervised clearance was 7.5 mm at 1.7 m/s. `test/check.py` uses each recorded clearance to ask how many stops would become contacts if the wheels kept moving at the original speed after the brake command. The brake tick stays fixed in these calculations.

| Extra coasting time | 0 ms | 10 ms | 25 ms | 50 ms | 100 ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| Projected contacts in 1,194 shared freezes | 0 | 5 | 11 | 62 | 83 |

Reducing braking from 2 to 1.8 m/s² with zero extra delay adds one ninth to the stopping distance and projects 51 contacts. Each calculation changes one assumption at a time.

Libero SoC 2026.1 routed both designs for the same MPF300T at 50 MHz. The current design computes the stopping distance once per run and uses shifts and adds for travel. Both builds used zero uSRAM and LSRAM blocks.

| Build | 4-LUTs | Flip-flops | Logic elements | Math blocks | Worst setup slack | Worst hold slack |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| [Baseline](https://github.com/Sanjayks683/UNANIMOUS/commit/48f99e6) | 1,379 | 912 | 1,410 | 12 | +8.196 ns | +0.071 ns |
| Current build with the two-run preset | 1,234 | 527 | 1,261 | 1 | +11.966 ns | +0.072 ns |

To reproduce the comparison, run each revision's `board/build.tcl` in a separate clean checkout. Use the current `test/route.py` in each checkout to read the layout, resource and SmartTime reports. Both runs had 15 locked pins and met multi-corner timing. Placement can vary between builds.

## Limits

Both paths share the clock and the motion model. The experiment assumes constant braking and straight travel. Contact counts as a collision. The raw-loss scenario freezes the shared sequence and removes the raw distance together. Losing the raw sensor near the braking boundary can leave too little time for the watchdog. A source that republishes an old range with new IDs defeats the age check. If the raw reading is also unavailable or falsely reports clear space, the monitor can miss the obstacle entirely. This is a simulation of control decisions, with no physical actuator or safety certification.

## Licence and credits

Copyright 2026 Sanjayks683. See [LICENSE](LICENSE). The test uses Icarus Verilog and Python's standard library.
