// =============================================================================
// tb_top.sv : top module. Clock, reset, DUT, interface; hands the interface to
// the UVM classes through uvm_config_db and starts the test.
// Default test: apb_full_test (override with +UVM_TESTNAME=...)
// =============================================================================
`timescale 1ns/1ps
`include "uvm_macros.svh"

module tb_top;
  import uvm_pkg::*;
  import apb_pkg::*;

  parameter int DEFAULT_WAIT = 0;

  logic PCLK = 1'b0;
  logic PRESETn;

  always #5 PCLK = ~PCLK;   // 100 MHz

  initial begin
    PRESETn = 1'b0;
    repeat (5) @(posedge PCLK);
    PRESETn = 1'b1;
  end

  apb_if vif (.PCLK(PCLK), .PRESETn(PRESETn));

  apb_slave #(.DEFAULT_WAIT(DEFAULT_WAIT)) dut (
    .PCLK    (PCLK),
    .PRESETn (PRESETn),
    .PSEL    (vif.PSEL),
    .PENABLE (vif.PENABLE),
    .PWRITE  (vif.PWRITE),
    .PADDR   (vif.PADDR),
    .PWDATA  (vif.PWDATA),
    .PRDATA  (vif.PRDATA),
    .PREADY  (vif.PREADY),
    .PSLVERR (vif.PSLVERR)
  );

  initial begin
    uvm_config_db#(virtual apb_if)::set(null, "uvm_test_top.*", "vif", vif);
    uvm_config_db#(int)::set(null, "uvm_test_top.*", "default_wait", DEFAULT_WAIT);
    run_test("apb_full_test");
  end

  // Waveform for EDA Playground (tick "Open EPWave after run").
  // Only the DUT's signals are dumped, to keep the file small.
  initial begin
    $dumpfile("dump.vcd");
    $dumpvars(1, tb_top.dut);
  end

endmodule
