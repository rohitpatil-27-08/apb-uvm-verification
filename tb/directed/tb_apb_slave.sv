// =============================================================================
// tb_apb_slave.sv : directed self-checking testbench for apb_slave (no UVM)
// Runs in Icarus Verilog:
//   iverilog -g2012 -o sim rtl/apb_slave.sv tb/directed/tb_apb_slave.sv && vvp sim
// Every transfer is checked against a small reference model:
// read data, PSLVERR and the number of wait states.
// =============================================================================
`timescale 1ns/1ps

module tb_apb_slave;

  parameter int DEFAULT_WAIT = 0;

  // ---------------- DUT signals ----------------
  logic        PCLK = 0;
  logic        PRESETn;
  logic        PSEL, PENABLE, PWRITE;
  logic [7:0]  PADDR;
  logic [31:0] PWDATA, PRDATA;
  logic        PREADY, PSLVERR;

  always #5 PCLK = ~PCLK;   // 100 MHz

  apb_slave #(.DEFAULT_WAIT(DEFAULT_WAIT)) dut (.*);

  // ---------------- Reference model ----------------
  logic [31:0] m_ctrl, m_scratch, m_data[4];
  logic        m_last_err;
  int          n_xfers = 0, n_errors = 0;

  function automatic void model_reset();
    m_ctrl     = {29'b0, 2'(DEFAULT_WAIT), 1'b0};
    m_scratch  = 32'h0;
    m_last_err = 1'b0;
    for (int i = 0; i < 4; i++) m_data[i] = 32'h0;
  endfunction

  function automatic bit addr_valid(input logic [7:0] a);
    return (a[1:0] == 2'b00) && (a <= 8'h1C);
  endfunction

  function automatic bit addr_is_ro(input logic [7:0] a);
    return (a == 8'h04) || (a == 8'h1C);
  endfunction

  function automatic int model_waits();
    return (m_ctrl[2:1] == 2'd3) ? 2 : int'(m_ctrl[2:1]);
  endfunction

  function automatic logic [31:0] model_read(input logic [7:0] a);
    case (a)
      8'h00: return m_ctrl;
      8'h04: return {30'b0, m_last_err, m_ctrl[0]};
      8'h08: return m_data[0];
      8'h0C: return m_data[1];
      8'h10: return m_data[2];
      8'h14: return m_data[3];
      8'h18: return m_scratch;
      8'h1C: return 32'hA0B1C2D3;
      default: return 32'h0;
    endcase
  endfunction

  function automatic void model_write(input logic [7:0] a, input logic [31:0] d);
    case (a)
      8'h00: m_ctrl     = d;
      8'h08: m_data[0]  = d;
      8'h0C: m_data[1]  = d;
      8'h10: m_data[2]  = d;
      8'h14: m_data[3]  = d;
      8'h18: m_scratch  = d;
      default: ;
    endcase
  endfunction

  // ---------------- Bus tasks ----------------
  // Inputs change on the falling edge; PREADY/PRDATA/PSLVERR are sampled on the
  // rising edge (the edge where the transfer completes).
  task automatic bus_idle(input int cycles);
    repeat (cycles) begin
      @(negedge PCLK);
      PSEL = 0; PENABLE = 0;
    end
  endtask

  task automatic apb_xfer(input  logic [7:0]  a,
                          input  logic        w,
                          input  logic [31:0] wd,
                          output logic [31:0] rd,
                          output logic        e,
                          output int          waits);
    @(negedge PCLK);                                 // SETUP
    PSEL = 1; PENABLE = 0; PADDR = a; PWRITE = w; PWDATA = w ? wd : 32'h0;
    @(negedge PCLK);                                 // ACCESS
    PENABLE = 1;
    // Sample on the rising edge, like a real APB master
    waits = 0;
    @(posedge PCLK);
    while (PREADY !== 1'b1 && waits <= 10) begin
      waits++;
      @(posedge PCLK);
    end
    if (waits > 10) begin
      $display("ERROR: PREADY timeout at addr 0x%02h", a);
      n_errors++;
    end
    rd = PRDATA;                                     // transfer completes on this edge
    e  = PSLVERR;
  endtask

  // One checked transfer: predict, drive, compare, update model
  task automatic check_xfer(input logic [7:0] a, input logic w, input logic [31:0] wd);
    logic [31:0] rd, exp_rd;
    logic        e, exp_e;
    int          waits, exp_waits;

    exp_e     = !addr_valid(a) || (w && addr_is_ro(a));
    exp_rd    = (w || exp_e) ? 32'h0 : model_read(a);
    exp_waits = model_waits();

    apb_xfer(a, w, wd, rd, e, waits);
    n_xfers++;

    if (e !== exp_e || rd !== exp_rd || waits != exp_waits) begin
      n_errors++;
      $display("ERROR @%0t: %s addr=0x%02h wdata=0x%08h | got rdata=0x%08h err=%0b waits=%0d | exp rdata=0x%08h err=%0b waits=%0d",
               $time, w ? "WRITE" : "READ ", a, wd, rd, e, waits, exp_rd, exp_e, exp_waits);
    end

    if (w && !exp_e) model_write(a, wd);
    m_last_err = exp_e;
  endtask

  task automatic do_reset();
    PSEL = 0; PENABLE = 0; PWRITE = 0; PADDR = 0; PWDATA = 0;
    PRESETn = 0;
    repeat (3) @(posedge PCLK);
    @(negedge PCLK) PRESETn = 1;
    model_reset();
  endtask

  // ---------------- Tests ----------------
  // RW register addresses and data patterns
  function automatic logic [7:0] rw_addr(input int i);
    case (i)
      0: return 8'h00;  1: return 8'h08;  2: return 8'h0C;
      3: return 8'h10;  4: return 8'h14;  default: return 8'h18;
    endcase
  endfunction

  function automatic logic [31:0] pattern(input int i);
    case (i)
      0: return 32'hFFFF_FFFF;  1: return 32'h5555_5555;  2: return 32'hAAAA_AAAA;
      3: return 32'h0000_0000;  default: return 32'h1234_5678;
    endcase
  endfunction

  logic [7:0]  a;
  logic        w;
  logic [31:0] d;

  initial begin
    $dumpfile("tb_apb_slave.vcd");
    $dumpvars(0, tb_apb_slave);

    do_reset();

    // 1. Reset values of all 8 registers
    $display("[T1] reset values");
    for (int a = 0; a <= 'h1C; a += 4) check_xfer(8'(a), 0, 0);

    // 2. Write then read every RW register with several patterns
    //    (CTRL keeps WAIT_SEL = 0 so the wait-state test stays separate)
    $display("[T2] write/read RW registers");
    for (int p = 0; p < 5; p++)
      for (int i = 0; i < 6; i++) begin
        // keep CTRL[2:1] = 0 here; wait states are tested in T5
        d = (rw_addr(i) == 8'h00) ? (pattern(p) & ~32'h6) : pattern(p);
        check_xfer(rw_addr(i), 1, d ^ {24'h0, rw_addr(i)});
        bus_idle(1);
        check_xfer(rw_addr(i), 0, 0);
      end

    // 3. Writes to read-only registers: error, no change; STATUS.LAST_ERR
    $display("[T3] read-only registers");
    check_xfer(8'h04, 1, 32'hFFFF_FFFF);
    check_xfer(8'h04, 0, 0);          // LAST_ERR = 1 from the previous write
    check_xfer(8'h04, 0, 0);          // LAST_ERR = 0 again
    check_xfer(8'h1C, 1, 32'h0);
    check_xfer(8'h1C, 0, 0);          // ID unchanged

    // 4. Invalid addresses: unaligned and out of range, read and write
    $display("[T4] invalid addresses");
    for (int i = 0; i < 6; i++) check_xfer(rw_addr(i) | 8'h01, 1, 32'hDEAD_0000);
    check_xfer(8'h06, 0, 0);
    check_xfer(8'h1F, 0, 0);
    check_xfer(8'h20, 1, 32'h1111_1111);
    check_xfer(8'h20, 0, 0);
    check_xfer(8'hFC, 1, 32'h2222_2222);
    check_xfer(8'hFF, 0, 0);
    for (int i = 0; i < 6; i++) check_xfer(rw_addr(i), 0, 0);   // nothing changed

    // 5. Wait states 0, 1, 2 and 3 (3 behaves as 2), with EN toggled
    $display("[T5] wait states");
    for (int ws = 0; ws < 4; ws++) begin
      check_xfer(8'h00, 1, (ws << 1) | (ws & 1));
      check_xfer(8'h08, 1, 32'hC0DE_0000 + ws);
      check_xfer(8'h08, 0, 0);
      check_xfer(8'h04, 0, 0);
      check_xfer(8'h20, 0, 0);       // error response also obeys wait states
      bus_idle(2);
    end

    // 6. Back-to-back transfers (no idle cycle) at each wait setting
    $display("[T6] back-to-back");
    for (int ws = 0; ws < 3; ws++) begin
      check_xfer(8'h00, 1, ws << 1);
      for (int k = 0; k < 8; k++) begin
        check_xfer(8'h10, 1, 32'hB2B0_0000 + (ws << 8) + k);
        check_xfer(8'h10, 0, 0);
        check_xfer(8'h1C, 1, 32'h0);  // error between good transfers
        check_xfer(8'h14, 1, ~k);
        check_xfer(8'h14, 0, 0);
      end
    end

    // 7. Random transfers
    $display("[T7] random");
    for (int k = 0; k < 2000; k++) begin
      a = ($urandom_range(0, 9) == 0) ? 8'($urandom) : 8'($urandom_range(0, 7) << 2);
      w = $urandom_range(0, 1);
      d = $urandom;
      check_xfer(a, w, d);
      if ($urandom_range(0, 2) == 0) bus_idle($urandom_range(1, 3));
    end

    // 8. Reset in the middle of a run
    $display("[T8] reset after activity");
    bus_idle(1);
    do_reset();
    for (int a = 0; a <= 'h1C; a += 4) check_xfer(8'(a), 0, 0);

    bus_idle(2);
    $display("--------------------------------------------------");
    $display("DEFAULT_WAIT=%0d  transfers=%0d  errors=%0d", DEFAULT_WAIT, n_xfers, n_errors);
    if (n_errors == 0) $display("TEST PASSED");
    else               $display("TEST FAILED");
    $display("--------------------------------------------------");
    $finish;
  end

  initial begin
    #2_000_000;
    $display("TEST FAILED: global timeout");
    $finish;
  end

endmodule
