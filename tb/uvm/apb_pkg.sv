// =============================================================================
// apb_pkg.sv : all UVM classes of the APB testbench, in dependency order
// =============================================================================
`timescale 1ns/1ps
`include "uvm_macros.svh"

package apb_pkg;
  import uvm_pkg::*;

  `include "apb_seq_item.sv"
  `include "apb_driver.sv"
  `include "apb_monitor.sv"
  `include "apb_agent.sv"
  `include "apb_reg_model.sv"
  `include "apb_scoreboard.sv"
  `include "apb_coverage.sv"
  `include "apb_env.sv"
  `include "apb_sequences.sv"
  `include "apb_tests.sv"
endpackage
