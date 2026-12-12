# APB Register Block: RTL + UVM Verification

An AMBA APB3 slave with eight 32-bit registers, verified with a UVM testbench (constrained-random sequences, scoreboard with a reference model, functional coverage, SVA protocol checks) and a directed SystemVerilog testbench.

![sim](https://github.com/rohitpatil-27-08/apb-uvm-verification/actions/workflows/sim.yml/badge.svg)

---

## Block diagram

**Design under test**

![APB slave block diagram](docs/apb_slave_block.svg)

**UVM testbench**

![UVM testbench architecture](docs/uvm_tb_architecture.svg)

---

## Features and specification

Full spec: [`docs/spec.md`](docs/spec.md)

| Item | Value |
|---|---|
| Protocol | AMBA APB3 (PREADY, PSLVERR) |
| Data / address width | 32 bits / 8 bits |
| Registers | 8 x 32-bit, word aligned, 0x00 to 0x1C |
| Wait states | 0, 1 or 2, selected at run time by `CTRL[2:1]` |
| Error response | PSLVERR on unaligned address, out-of-range address, write to a read-only register |
| Reset | `PRESETn`, active low, asynchronous |

**Ports:** `PCLK, PRESETn, PSEL, PENABLE, PWRITE, PADDR[7:0], PWDATA[31:0]` in; `PRDATA[31:0], PREADY, PSLVERR` out.

**Parameters:** `ADDR_W` (8), `DEFAULT_WAIT` (reset value of `CTRL[2:1]`, 0 to 2), `ID_VALUE` (`32'hA0B1C2D3`).

**Register map**

| Offset | Name | Access | Reset | Description |
|---|---|---|---|---|
| 0x00 | CTRL | RW | `{29'b0, DEFAULT_WAIT, 1'b0}` | `[0]` EN, `[2:1]` WAIT_SEL (3 behaves as 2) |
| 0x04 | STATUS | RO | 0 | `[0]` EN (copy of CTRL[0]), `[1]` LAST_ERR (previous transfer had PSLVERR) |
| 0x08 to 0x14 | DATA0 to DATA3 | RW | 0 | General purpose |
| 0x18 | SCRATCH | RW | 0 | Scratch |
| 0x1C | ID | RO | 0xA0B1C2D3 | Fixed ID |

---

## Design decisions

- **APB3, not APB4:** a register block with full-word accesses does not need byte strobes (PSTRB) or protection bits (PPROT).
- **Wait states programmable in CTRL:** one simulation run can reach 0, 1 and 2 wait states, so wait-state coverage closes in a single run. `DEFAULT_WAIT` still sets the reset value.
- **Phase decoded from PSEL/PENABLE; only a wait counter is stored:** IDLE, SETUP and ACCESS are the master's states. The slave only needs to know how long to hold PREADY low.
- **Combinational PREADY:** with 0 wait states PREADY is already high in the first ACCESS cycle. A registered PREADY that is only set during ACCESS would add a hidden wait state.
- **Registers change only on the completing cycle** (`PSEL && PENABLE && PREADY`), so a transfer with wait states writes exactly once.
- **Unaligned addresses are errors:** 0x05 is never silently aliased onto 0x04.
- **STATUS is derived, not stored:** it reflects real behaviour (EN and the last error), which gives the read-only register something to verify.

---

## Verification approach

### UVM testbench (`tb/uvm/`)
| Component | Role |
|---|---|
| `apb_seq_item` | One transfer. Random address kind (valid 85%, unaligned 5%, out of range 10%), direction, data (corner patterns weighted), idle cycles before it |
| Sequences | `reset_check`, `write_read_all`, `wait_state`, `b2b` (back-to-back), `ro_write`, `invalid_addr`, `random`, `wave_demo` |
| `apb_driver` | Acts as the APB master: SETUP, then ACCESS until PREADY; supports back-to-back transfers |
| `apb_monitor` | Passive. Rebuilds each completed transfer from the pins, counts wait states and idle gaps |
| `apb_scoreboard` | Reference register model; checks PRDATA, PSLVERR and the number of wait states for every transfer |
| `apb_coverage` | Register x direction, wait states x direction, response kind x wait states, back-to-back direction pairs, data patterns, STATUS.LAST_ERR |
| `apb_if` | Clocking blocks; 12 SVA protocol assertions and 6 cover properties |

**Tests:** `apb_smoke_test`, `apb_random_test`, `apb_error_test`, `apb_full_test` (all sequences in one run, used for coverage closure), `apb_wave_test` (about 12 transfers, for waveform viewing).

**SVA checks:** SETUP is followed by ACCESS; PENABLE only with PSEL; address, direction and data stay stable until completion; a wait state holds ACCESS; PENABLE drops after completion; PREADY within 2 wait states; PSLVERR only in the completing cycle; PRDATA zero outside a read completion; no X/Z on request, write data, response or read data.

### Bug injection
The RTL has six planted bugs behind compile-time defines (`BUG_RO_NO_ERR`, `BUG_DATA3_ALIAS`, `BUG_EXTRA_WAIT`, `BUG_SCRATCH_RESET`, `BUG_PSLVERR_IDLE`, `BUG_UNALIGNED_OK`). Each must be caught by the scoreboard, an assertion or an illegal coverage bin. See [`docs/spec.md`](docs/spec.md) section 7.

### Directed testbench (`tb/directed/`)
A plain SystemVerilog testbench that runs in Icarus Verilog, used to check the RTL before the UVM bench and in CI. It covers reset values, every register with data patterns, read-only writes, invalid addresses, every wait setting, back-to-back transfers, 2,000 random transfers and a reset after activity.

---

## Results

### Directed testbench (Icarus Verilog 12)
| Run | Transfers checked | Errors |
|---|---|---|
| DEFAULT_WAIT = 0 | 2,242 | 0 |
| DEFAULT_WAIT = 1 | 2,242 | 0 |
| DEFAULT_WAIT = 2 | 2,242 | 0 |

Bug injection with the directed testbench: 5 of 6 bugs caught. `BUG_PSLVERR_IDLE` is not visible to it, because the error only appears while the bus is idle; the UVM SVA check `a_slverr_only_on_done` targets exactly this bug. Logs: [`docs/results/`](docs/results/).

### Synthesis (Yosys, generic gates)
195 flip-flops (6 x 32 RW bits, LAST_ERR, 2-bit wait counter), 624 generic cells, no latches.

### UVM (EDA Playground, Synopsys VCS, UVM 1.2)
| Metric | Value |
|---|---|
| `apb_full_test` | **PASSED**, 0 UVM errors, 0 fatals |
| Transfers checked | **3,515** (1,755 reads, 1,760 writes, 938 error responses), 0 mismatches |
| Functional coverage | **100%** (10 coverpoints and crosses) |
| SVA | 12 assertions, 0 failures; 6 cover properties all hit (1,911 back-to-back transfers) |
| Bug injection | **6 of 6** planted bugs detected |

| Planted bug | Caught by |
|---|---|
| Write to a read-only register gives no error | Scoreboard; coverage hole on `ERR_RO_WRITE` |
| DATA3 writes land in DATA2 | Scoreboard (read data) |
| One extra wait state | Scoreboard, SVA `a_bounded_wait`, illegal coverage bin |
| SCRATCH wrong reset value | Scoreboard, via the reset-value read sequence (coverage stayed 100%) |
| PSLVERR high while the bus is idle | SVA `a_slverr_only_on_done` only |
| Unaligned addresses accepted | Scoreboard (coverage stayed 100%) |

Full details, including a stimulus imbalance found and fixed on the first run: [`docs/results/uvm_results.md`](docs/results/uvm_results.md).

### Waveform (`apb_wave_test`, EPWave)
![APB waveform: 0, 1 and 2 wait states, back-to-back transfers and error responses](docs/waveform_apb_wave_test.png)

Left to right: reset release; read of ID (0 wait states); write then back-to-back read of DATA0; CTRL set to 1 wait state; CTRL set to 2 wait states; write to the read-only ID and an unaligned read, each answered with a **PSLVERR** pulse; read of STATUS returning LAST_ERR = 1.

---

## How to run

### UVM testbench: EDA Playground
EDA Playground (open and click **Run**): https://www.edaplayground.com/x/cAa_

Or paste `eda_playground/testbench.sv` and `eda_playground/design.sv` into a new playground with **UVM 1.2** and **Synopsys VCS**, and set the run options to `+UVM_TESTNAME=apb_full_test`. Full steps, other tests and the bug-injection demo: [`docs/RUN.md`](docs/RUN.md).

### Open-source checks: one command
Needs Icarus Verilog 12+, Yosys and Python 3.
```
make            # directed testbench (DEFAULT_WAIT 0, 1, 2) + bug injection + Yosys synthesis
```
Other targets: `make sim WAIT=1`, `make bugs`, `make synth`, `make eda`, `make uvm SIM=vcs|xrun TEST=<test>`, `make clean`.

---

## Folder structure
```
rtl/apb_slave.sv              APB3 register block (with bug-injection defines)
tb/uvm/                       UVM testbench (interface + SVA, agent, scoreboard, coverage, sequences, tests, top)
tb/directed/tb_apb_slave.sv   directed self-checking testbench (Icarus)
eda_playground/               two-file copy of the design and UVM testbench for EDA Playground (generated)
scripts/                      EDA Playground generator, bug-injection runner
docs/                         spec, run guide, block diagrams, results
.github/workflows/sim.yml     CI: directed sims, bug injection, synthesis
Makefile                      one-command runs
```

---

## What I learned
- **How a UVM testbench runs end to end.** Sequences create transfers, the driver puts them on the pins, the monitor rebuilds them from the bus, and the scoreboard and coverage check them. This was my first UVM run on a commercial simulator.
- **Bug injection proves the testbench, not just the design.** A passing test only means something if planted bugs make it fail; all 6 did.
- **100% functional coverage is not the same as good stimulus.** The first run hit every bin but had only 148 reads out of 3,515 transfers. The scoreboard's read/write counts exposed it, and `solve write before wdata` fixed it.
- **Scoreboards and assertions see different things.** The scoreboard checks completed transfers, so a PSLVERR glitch on an idle bus was caught only by an SVA check that runs every cycle.
- **Some bugs are rare and some cascade.** A wrong SCRATCH reset value showed up in just 1 transfer (only the reset-value read sequence caught it), while accepting unaligned addresses produced 184 errors from one root cause.

## Possible extensions
- UVM register model (RAL) with `uvm_reg` and a frontdoor adapter
- APB4 byte strobes (PSTRB) and protection (PPROT)
- AXI-Lite version of the same register block
- Reset in the middle of traffic, with the scoreboard model reset from the monitor
- Formal proof of the protocol assertions with SymbiYosys

## License
MIT, see [LICENSE](LICENSE).
