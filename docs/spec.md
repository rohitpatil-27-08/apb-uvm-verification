# APB Register-Block Slave: Specification

## 1. Overview
An AMBA **APB3** slave (PREADY + PSLVERR, no PSTRB/PPROT) holding eight 32-bit registers.
It is the device under test (DUT) for the UVM testbench in `tb/uvm/`.

| Item | Value |
|---|---|
| Protocol | AMBA APB3 |
| Data width | 32 bits |
| Address width | `ADDR_W` = 8 (byte addresses 0x00 to 0xFF) |
| Registers | 8 x 32-bit, word aligned, 0x00 to 0x1C |
| Wait states | 0, 1 or 2, selected at run time by `CTRL[2:1]` |
| Errors | PSLVERR on invalid address, unaligned address, write to a read-only register |
| Reset | `PRESETn`, active low, asynchronous assert, synchronous to PCLK on release |

## 2. Parameters
| Parameter | Default | Meaning |
|---|---|---|
| `ADDR_W` | 8 | Width of PADDR |
| `DEFAULT_WAIT` | 0 | Reset value of `CTRL[2:1]` (number of wait states after reset, 0 to 2) |
| `ID_VALUE` | `32'hA0B1C2D3` | Value of the read-only ID register |

## 3. Register map
| Offset | Name | Access | Reset value | Description |
|---|---|---|---|---|
| 0x00 | CTRL | RW | `{29'b0, DEFAULT_WAIT[1:0], 1'b0}` | `[0]` EN (enable flag). `[2:1]` WAIT_SEL: number of wait states for every later transfer (0, 1, 2; the value 3 behaves as 2). `[31:3]` general-purpose storage. All 32 bits read back as written. |
| 0x04 | STATUS | RO | 0x0000_0000 | `[0]` EN: copy of `CTRL[0]`. `[1]` LAST_ERR: 1 if the previous completed transfer ended with PSLVERR. `[31:2]` read as 0. |
| 0x08 | DATA0 | RW | 0x0000_0000 | General-purpose data |
| 0x0C | DATA1 | RW | 0x0000_0000 | General-purpose data |
| 0x10 | DATA2 | RW | 0x0000_0000 | General-purpose data |
| 0x14 | DATA3 | RW | 0x0000_0000 | General-purpose data |
| 0x18 | SCRATCH | RW | 0x0000_0000 | Scratch register for software tests |
| 0x1C | ID | RO | `ID_VALUE` (0xA0B1C2D3) | Fixed identification value |

## 4. Transfer behaviour
APB transfers have two phases:
- **SETUP** (`PSEL=1, PENABLE=0`): one cycle. PADDR, PWRITE and PWDATA are valid.
- **ACCESS** (`PSEL=1, PENABLE=1`): lasts until `PREADY=1`. Each cycle with `PREADY=0` is one wait state.

The slave decodes the phase from PSEL and PENABLE. Its only state is a wait counter that loads `WAIT_SEL` (capped at 2) in the SETUP cycle and counts down during ACCESS.
`PREADY = ACCESS phase && counter == 0`, so with 0 wait states PREADY is already high in the first ACCESS cycle.

A transfer **completes** on the rising edge where `PSEL && PENABLE && PREADY` is high. All register updates happen on that edge only.

The wait setting used for a transfer is the `CTRL[2:1]` value at its SETUP cycle. A write to CTRL changes the wait states of the transfers after it, not its own.

## 5. Error rules (PSLVERR)
PSLVERR is high only in the completing cycle, and only when one of these holds:
1. **Unaligned address:** `PADDR[1:0] != 2'b00` (read or write).
2. **Out-of-range address:** `PADDR > 0x1C` (read or write).
3. **Write to a read-only register:** a write to STATUS (0x04) or ID (0x1C).

On an error:
- writes change no register;
- reads return `PRDATA = 0`;
- `STATUS.LAST_ERR` is set to 1. Any transfer that completes without an error clears it.

In every other cycle PSLVERR is 0. PRDATA is 0 except in the completing cycle of a successful read.

## 6. Design decisions (and why)
| Decision | Reason |
|---|---|
| APB3, not APB4 | Register block with full-word accesses; PSTRB/PPROT add scope without new verification ideas. AXI-Lite or APB4 is a possible extension. |
| Wait states programmable through `CTRL[2:1]` | One simulation run can exercise 0, 1 and 2 wait states, so wait-state coverage closes in a single run (merging coverage across runs is awkward on EDA Playground). `DEFAULT_WAIT` still sets the reset value. |
| Phase decoded from PSEL/PENABLE; only a wait counter is stored | IDLE, SETUP and ACCESS are the master's states. The slave only needs to know how long to hold PREADY low. |
| Combinational PREADY, PRDATA and PSLVERR | No hidden extra wait state, and the outputs line up with the completing cycle. Registered outputs would need PREADY set at the end of SETUP. |
| Unaligned addresses are errors | Avoids silently aliasing 0x05 onto 0x04; software bugs show up at once. |
| Asynchronous active-low reset | Registers reset even with no clock running; standard for AMBA PRESETn. |

## 7. Bug-injection switches (for the verification demo)
Compile the RTL with one of these defines to plant a known bug. The testbench must catch each one.

| Define | Bug | Expected to be caught by |
|---|---|---|
| `BUG_RO_NO_ERR` | Write to STATUS or ID does not raise PSLVERR | Scoreboard (PSLVERR mismatch) |
| `BUG_DATA3_ALIAS` | Writes to DATA3 land in DATA2 | Scoreboard (read data mismatch) |
| `BUG_EXTRA_WAIT` | One extra wait state on every transfer | Scoreboard (wait-cycle mismatch); SVA bounded-wait check at WAIT_SEL=2 |
| `BUG_SCRATCH_RESET` | SCRATCH resets to 0xDEADBEEF | Scoreboard (reset-value read) |
| `BUG_PSLVERR_IDLE` | PSLVERR goes high while the bus is idle | SVA (`PSLVERR` only in completing cycle) |
| `BUG_UNALIGNED_OK` | Unaligned addresses are accepted | Scoreboard (PSLVERR mismatch), error test only |
