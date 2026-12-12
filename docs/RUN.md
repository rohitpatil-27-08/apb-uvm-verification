# How to run

## 1. UVM testbench on EDA Playground (VCS / Xcelium / Riviera-PRO)

1. Log in at https://www.edaplayground.com (commercial simulators need a free account).
2. Left panel:
   - **Testbench + Design:** SystemVerilog/Verilog
   - **UVM / OVM:** UVM 1.2
   - **Tools & Simulators:** Synopsys VCS (Cadence Xcelium or Aldec Riviera-PRO also work)
   - Tick **Open EPWave after run** if you want the waveform.
3. Paste `eda_playground/testbench.sv` into the left editor (testbench.sv) and `eda_playground/design.sv` into the right editor (design.sv).
4. **Run options:** `+UVM_TESTNAME=apb_full_test +UVM_VERBOSITY=UVM_LOW`
5. Click **Run**. At the end of the log, look for:
   - `*** TEST PASSED: apb_full_test (N transfers checked) ***`
   - the `Scoreboard:` line (transfers, reads, writes, error responses, mismatches)
   - the `Functional coverage` table from `COV`
   - `UVM_ERROR : 0` and `UVM_FATAL : 0` in the report summary

Other tests: `apb_smoke_test`, `apb_random_test`, `apb_error_test`.
Waveform: run `apb_wave_test` with **Open EPWave after run** ticked; its ~12 transfers fit on one screen (the full test is too long to view in EPWave).
Different random seed (VCS): add `+ntb_random_seed=<number>` to the run options.
More detail in the log: `+UVM_VERBOSITY=UVM_HIGH` prints every transfer.

## 2. Bug-injection demo
Add one define to the **compile options** (keep the existing options, append this), run `apb_full_test`, and record what fails.

| Compile option | Planted bug | Expected to be caught by |
|---|---|---|
| `+define+BUG_RO_NO_ERR` | Write to STATUS/ID gives no PSLVERR | Scoreboard: PSLVERR mismatch |
| `+define+BUG_DATA3_ALIAS` | DATA3 writes land in DATA2 | Scoreboard: PRDATA mismatch |
| `+define+BUG_EXTRA_WAIT` | One extra wait state | Scoreboard: wait-state mismatch; SVA `a_bounded_wait`; coverage illegal bin `TOO_LONG` |
| `+define+BUG_SCRATCH_RESET` | SCRATCH resets to 0xDEADBEEF | Scoreboard: PRDATA mismatch on the reset read |
| `+define+BUG_PSLVERR_IDLE` | PSLVERR high while the bus is idle | SVA `a_slverr_only_on_done` (the directed testbench misses this one) |
| `+define+BUG_UNALIGNED_OK` | Unaligned addresses accepted | Scoreboard: PSLVERR mismatch |

Every bug run should end with `*** TEST FAILED ***`. Note the first error message for each.

## 3. Open-source checks: one command
Needs Icarus Verilog 12+, Yosys and Python 3.
```
make            # directed testbench at DEFAULT_WAIT 0, 1, 2 + bug injection + Yosys synthesis
make sim WAIT=2 # directed testbench once
make bugs       # directed testbench once per planted bug
make synth      # Yosys: no latches, cell count
make clean
```
The waveform of the last `make sim` is `build/tb_apb_slave.vcd` (open it in GTKWave).
The same `make` runs on GitHub Actions on every push (`.github/workflows/sim.yml`).

## 4. UVM with a local commercial simulator
```
make uvm SIM=vcs  TEST=apb_full_test
make uvm SIM=xrun TEST=apb_error_test
```

Compile order: `rtl/apb_slave.sv tb/uvm/apb_if.sv tb/uvm/apb_pkg.sv tb/uvm/tb_top.sv` with `+incdir+tb/uvm` and the UVM library.

`eda_playground/*.sv` is generated from the modular files. Edit the modular files, then run `make eda`.
