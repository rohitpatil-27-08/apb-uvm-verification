// =============================================================================
// apb_if.sv : APB interface with clocking blocks and SVA protocol checks
// =============================================================================
`timescale 1ns/1ps
`include "uvm_macros.svh"

interface apb_if (input logic PCLK, input logic PRESETn);
  import uvm_pkg::*;

  logic        PSEL;
  logic        PENABLE;
  logic        PWRITE;
  logic [7:0]  PADDR;
  logic [31:0] PWDATA;
  logic [31:0] PRDATA;
  logic        PREADY;
  logic        PSLVERR;

  // Driver reads the slave's response through this block: values are sampled
  // just before the clock edge (#1step), so there is no race with the DUT.
  // The driver writes the request signals directly with non-blocking assignments.
  clocking drv_cb @(posedge PCLK);
    default input #1step;
    input PREADY, PRDATA, PSLVERR;
  endclocking

  // Monitor samples everything through this block (passive, never drives)
  clocking mon_cb @(posedge PCLK);
    default input #1step;
    input PRESETn, PSEL, PENABLE, PWRITE, PADDR, PWDATA, PRDATA, PREADY, PSLVERR;
  endclocking

  // ---------------------------------------------------------------------------
  // SVA protocol checks (AMBA APB3 rules + this slave's own rules)
  // A failure is reported as a UVM_ERROR, so it fails the test.
  // ---------------------------------------------------------------------------
  default clocking sva_cb @(posedge PCLK); endclocking
  default disable iff (!PRESETn);

  wire setup  = PSEL && !PENABLE;
  wire access = PSEL &&  PENABLE;
  wire done   = PSEL &&  PENABLE && PREADY;

  // 1. SETUP lasts exactly one cycle and is always followed by ACCESS
  a_setup_to_access: assert property (setup |=> access)
    else `uvm_error("APB_SVA", "SETUP was not followed by ACCESS")

  // 2. PENABLE is only allowed while PSEL is high
  a_penable_needs_psel: assert property (PENABLE |-> PSEL)
    else `uvm_error("APB_SVA", "PENABLE high without PSEL")

  // 3. Address, direction and write data stay stable until the transfer completes
  a_stable_until_done: assert property (
      (PSEL && !done) |=> PSEL && $stable(PADDR) && $stable(PWRITE) && $stable(PWDATA))
    else `uvm_error("APB_SVA", "PADDR/PWRITE/PWDATA changed before the transfer completed")

  // 4. A wait state keeps the bus in ACCESS
  a_wait_holds_access: assert property ((access && !PREADY) |=> access)
    else `uvm_error("APB_SVA", "Master left ACCESS during a wait state")

  // 5. After a transfer completes, PENABLE drops (next cycle is IDLE or a new SETUP)
  a_enable_drops: assert property (done |=> !PENABLE)
    else `uvm_error("APB_SVA", "PENABLE still high after the transfer completed")

  // 6. Slave answers within 2 wait states (this slave's maximum)
  a_bounded_wait: assert property (setup |=> ##[0:2] PREADY)
    else `uvm_error("APB_SVA", "PREADY not seen within 2 wait states")

  // 7. PSLVERR is only driven in the completing cycle
  a_slverr_only_on_done: assert property (PSLVERR |-> done)
    else `uvm_error("APB_SVA", "PSLVERR high outside the completing cycle")

  // 8. PRDATA is 0 except in the completing cycle of a read (this slave's rule)
  a_prdata_zero_otherwise: assert property (!(done && !PWRITE) |-> (PRDATA == 32'h0))
    else `uvm_error("APB_SVA", "PRDATA not zero outside a read completion")

  // 9. No X/Z on the bus when it matters
  a_no_x_request: assert property (PSEL |-> !$isunknown({PENABLE, PWRITE, PADDR}))
    else `uvm_error("APB_SVA", "X/Z on PENABLE/PWRITE/PADDR during a transfer")
  a_no_x_wdata: assert property ((PSEL && PWRITE) |-> !$isunknown(PWDATA))
    else `uvm_error("APB_SVA", "X/Z on PWDATA during a write")
  a_no_x_response: assert property (access |-> !$isunknown({PREADY, PSLVERR}))
    else `uvm_error("APB_SVA", "X/Z on PREADY/PSLVERR during ACCESS")
  a_no_x_rdata: assert property ((done && !PWRITE) |-> !$isunknown(PRDATA))
    else `uvm_error("APB_SVA", "X/Z on PRDATA at read completion")

  // ---------------------------------------------------------------------------
  // Cover properties: proof that interesting bus scenarios actually happened
  // ---------------------------------------------------------------------------
  c_back_to_back:  cover property (done ##1 setup);
  c_zero_wait:     cover property (setup ##1 done);
  c_one_wait:      cover property (setup ##1 (access && !PREADY) ##1 done);
  c_two_waits:     cover property (setup ##1 (access && !PREADY)[*2] ##1 done);
  c_read_error:    cover property (done && !PWRITE && PSLVERR);
  c_write_error:   cover property (done &&  PWRITE && PSLVERR);

endinterface
