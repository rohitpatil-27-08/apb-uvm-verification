# UVM results (EDA Playground)

Simulator: Synopsys VCS X-2025.06-SP1, UVM 1.2. Test: `apb_full_test`, default seed.
Playground: https://www.edaplayground.com/x/cAa_

## Clean run (12 Dec 2026)

| Metric | Value |
|---|---|
| Result | **TEST PASSED**, UVM_ERROR 0, UVM_FATAL 0 |
| Transfers checked by the scoreboard | **3,515** (1,755 reads, 1,760 writes, 938 error responses) |
| Mismatches | **0** |
| Functional coverage | **100%** (all 10 coverpoints and crosses) |
| SVA assertions | 12, 0 failures |
| Simulated time | 153.6 µs at 100 MHz |

Cover properties (number of times each scenario happened):

| Cover property | Hits |
|---|---|
| Back-to-back transfers | 1,911 |
| 0 wait states | 965 |
| 1 wait state | 719 |
| 2 wait states | 1,831 |
| Read error response | 285 |
| Write error response | 653 |

2 wait states are the most common because CTRL.WAIT_SEL values 2 and 3 both give 2 wait states.

### Stimulus fix found on the first run
The first run also passed with 100% coverage, but the scoreboard counts showed only 148 reads against 3,367 writes.
Cause: in `apb_seq_item`, direction and data were solved together, and reads force `wdata == 0`, a low-weight value in the data `dist`, so the solver favoured writes.
Fix: `write dist {0 := 50, 1 := 50}; solve write before wdata;` and the data `dist` applied to writes only.
Lesson: 100% functional coverage does not prove the stimulus is balanced; the scoreboard statistics did.

## Bug injection (one planted bug per run)

| Planted bug (`+define+`) | Result | Caught by | First detection |
|---|---|---|---|
| `BUG_RO_NO_ERR`: write to STATUS/ID gives no PSLVERR | FAILED, 405 errors | Scoreboard: PSLVERR mismatch, and STATUS.LAST_ERR read-data mismatch. Coverage also fell to 95.45% (`ERR_RO_WRITE` bin never hit) | 1,165 ns |
| `BUG_DATA3_ALIAS`: DATA3 writes land in DATA2 | FAILED, 252 errors | Scoreboard: read-data mismatch | |
| `BUG_EXTRA_WAIT`: one extra wait state | FAILED | Scoreboard wait-state check (95 ns), SVA `a_bounded_wait` (495 ns), illegal coverage bin `cp_wait.TOO_LONG` (505 ns; VCS stops the run on an illegal bin) | 95 ns |
| `BUG_SCRATCH_RESET`: SCRATCH resets to 0xDEADBEEF | FAILED, 1 error | Scoreboard, only through the reset-value read in `apb_reset_check_seq`; coverage still 100% | 275 ns |
| `BUG_PSLVERR_IDLE`: PSLVERR high while the bus is idle | FAILED | SVA `a_slverr_only_on_done` only (thousands of failures; the run hit EDA Playground's 5,000-line log limit). The scoreboard and the directed testbench cannot see it | |
| `BUG_UNALIGNED_OK`: unaligned addresses accepted | FAILED, 184 errors | Scoreboard: PSLVERR mismatch, then data and wait-state mismatches as unaligned writes alias onto real registers (a write to 0x02 changed CTRL) | |

**6 of 6 planted bugs detected.** Two bugs (`BUG_SCRATCH_RESET`, `BUG_UNALIGNED_OK`) left functional coverage at 100% and were found only by checkers; one (`BUG_PSLVERR_IDLE`) was found only by an assertion.
