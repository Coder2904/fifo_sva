# Synchronous FIFO with SVA Assertions

![SystemVerilog](https://img.shields.io/badge/SVA-SystemVerilog%20Assertions-blue)
![Simulators](https://img.shields.io/badge/sim-Verilator%20%7C%20Icarus-informational)
![Regression](https://img.shields.io/badge/regression-18%2F18%20pass-brightgreen)
![Mutation](https://img.shields.io/badge/bugs%20caught-8%2F8-brightgreen)

A **property layer** (SystemVerilog Assertions) and a companion **data-integrity checker** built on top of a synchronous FIFO. The FIFO source (`rtl/sync_fifo.v`) is never edited: the assertions live in their own module and are attached with `bind`.

The project's point is to show that the assertions actually catch bugs. Eight deliberately injected bugs are each caught, and the log shows *which* check caught which bug.

---

## Features

- **Five named SVA properties** (P1-P5) and six `cover property` statements so a pass cannot be vacuous.
- **Non-intrusive**: a `bind` statement attaches the checker inside the FIFO. The checker has only input ports, so it cannot influence the design.
- **Companion checker** (`tb/tb_sync_fifo.sv`): a reference-queue scoreboard that proves strict FIFO order and cross-checks `full` / `empty` against the model occupancy every cycle.
- **Two simulators, two jobs**: Verilator (`--assert`) runs all SVA; Icarus (4-state) exercises the X/Z check through a 4-state twin of `p_no_x_propagation`.
- **Mutation proof**: `scripts/mutate.sh` injects 8 one-line bugs into a copy of the FIFO. All 8 are caught, 1 of them only by the companion checker.
- **Regression**: 6 configurations x 3 seeds on both simulators, 18/18 pass.

## Repository layout

```
.
├── rtl/
│   └── sync_fifo.v          # synchronous FIFO (unchanged by the SVA layer)
├── sva/
│   ├── fifo_props.sv        # P1-P5 + covers (pure observer module)
│   └── fifo_bind.sv         # bind: exposes mem[head] and zero-extended pointers
├── tb/
│   └── tb_sync_fifo.sv      # reference-queue checker, tests T1..T8, 4-state X twin
├── scripts/
│   ├── run.sh               # clean run: verilator | icarus | all
│   ├── mutate.sh            # 8 mutants -> sim/mutation.log
│   └── regress.sh           # configurations x seeds -> sim/regression.log
├── sim/                     # logs of the runs quoted below
└── docs/
    └── DOCUMENTATION.pdf     # full design + verification documentation
```

## Quick start

**Requirements:** Verilator 5.x (tested with 5.020, needs `--binary --timing --assert`) and Icarus Verilog 12 (`-g2012`).

```bash
scripts/run.sh all          # clean run: Verilator (all SVA) + Icarus (4-state X check)
scripts/mutate.sh           # the "assertions have teeth" proof
scripts/regress.sh          # 6 configurations x 3 seeds, both simulators
```

`scripts/run.sh [verilator|icarus|all] [seed] [WIDTH] [DEPTH]` selects the simulator, seed and parameters. A passing run ends with `RESULT: ALL TESTS PASSED`.

To run on EDA Playground (Aldec Riviera-PRO, which is 4-state and runs the concurrent X property natively), see [Docs/DOCUMENTATION.pdf](Docs/DOCUMENTATION.pdf#10-running-on-eda-playground-riviera-pro).

## The design

`sync_fifo #(WIDTH, DEPTH)`: single clock, synchronous active-low reset, `DEPTH` a power of two (>= 2). Ports: `clk, rst_n, wr_en, wr_data, rd_en, rd_data, full, empty`.

- Pointers carry **one extra wrap bit**: `AW+1` bits wide, counting `0 .. 2*DEPTH-1`.
- `empty = (wr_ptr == rd_ptr)`; `full` = wrap bits differ and slot bits equal.
- Accepted write = `wr_en && !full`; accepted read = `rd_en && !empty`. Requests that are not accepted have no side effects.
- `rd_data` is **registered**: a word popped in cycle N is on `rd_data` in cycle N+1.
- Simultaneous read and write: both accepted when 0 < occupancy < DEPTH; only the write when empty; only the read when full.

## Properties

| ID | Name | What must never happen | Where |
|---|---|---|---|
| P1 | `p_no_write_when_full` | `wr_en` while `full` advances `wr_ptr` **or** corrupts a stored word | SVA |
| P2 | `p_no_read_when_empty` | `rd_en` while `empty` advances `rd_ptr` **or** puts a spurious value on `rd_data` | SVA |
| P3 | `p_no_full_and_empty` | `full` and `empty` high in the same cycle | SVA |
| P4 | `p_pointer_range` | `wr_ptr` or `rd_ptr` outside `0 .. 2*DEPTH-1` | SVA |
| P5 | `p_no_x_propagation` | `rd_data`, `full` or `empty` is X/Z once reset has deasserted | SVA + 4-state twin in the testbench |
| D1 | data integrity | a read returns something other than the oldest unread write | companion checker (not SVA) |

The headline property, P1:

```systemverilog
property p_no_write_when_full;
    @(posedge clk) disable iff (!rst_n)
    (wr_en && full) |=> ($stable(wr_ptr) && ($past(rd_en) || $stable(head_data)));
endproperty
```

Every assertion is `disable iff (!rst_n)` and has an `a_` label (`a_p_no_write_when_full`, ...).

## Results

Clean RTL, default configuration (`WIDTH=8, DEPTH=16`, seed 1, Verilator with all SVA):

```
checks executed : 53266      errors : 0      RESULT: ALL TESTS PASSED
accepted writes / reads         : 5550 / 5534
write attempts while full       : 3598     <- P1 antecedent exercised
read attempts while empty       : 3640     <- P2 antecedent exercised
wr_ptr wraparounds              : 172
max occupancy reached           : 16 of 16
```

Regression: `WIDTH/DEPTH` = 8/16, 8/2, 8/4, 32/8, 16/64, 1/32 with seeds 1, 7, 42 on Verilator and Icarus: **18/18 pass**, no assertion fires, no scoreboard mismatch.

### The assertions have teeth

| ID | One-line bug injected into a copy of the FIFO | Caught by |
|---|---|---|
| M1 | full-check removed (`do_wr = wr_en`) | `p_no_write_when_full` |
| M2 | empty-check removed (`do_rd = rd_en`) | `p_no_read_when_empty` |
| M3 | `full` ignores the wrap bit | `p_no_full_and_empty` |
| M4 | pointers one bit too wide, never wrap at 2*DEPTH | `p_pointer_range` |
| M5 | memory write not guarded by `full`, oldest word overwritten | `p_no_write_when_full` (data clause) |
| M6 | `rd_data` loads on read-while-empty | `p_no_read_when_empty` (`rd_data` clause) |
| M7 | LIFO instead of FIFO read order | **companion checker only** |
| M8 | `rd_data` not reset | `p_no_x_propagation` (4-state, Icarus) |

For M1 the assertion fires at 605 ns, on the first write attempted while full, *before* any wrong data is read back: it flags the cause, not a downstream symptom. M7 shows why data ordering is a separate checker: every SVA property passes on a FIFO that returns the right kind of value in the wrong order.

## Limitations

- **Verilator is 2-state**, so `$isunknown` is constant 0 there and the concurrent `p_no_x_propagation` cannot fail. The X check is exercised by a 4-state twin under Icarus (M8). The concurrent version has not been run on a 4-state SVA simulator in this workspace; run it on Riviera-PRO to close that gap.
- Verilator stops at the first assertion failure, so each mutant shows one assertion.
- The six `cover property` statements are accepted by Verilator but not reported there; the testbench counters stand in for them.
- `DEPTH` must be a power of two; `DEPTH = 1` is not supported.

Full details, the first-principles derivation of each property and the bug log are in [`Docs/DOCUMENTATION.pdf`](Docs/DOCUMENTATION.pdf).

