// AUTO-GENERATED for EDA Playground from tb/uvm/*.sv -- edit the source files, not this one.
// EDA Playground settings: UVM 1.2, SystemVerilog, Synopsys VCS (or Cadence Xcelium / Aldec Riviera-PRO)
// Run options: +UVM_TESTNAME=apb_full_test   (or apb_smoke_test / apb_random_test / apb_error_test)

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


// =============================================================================
// apb_pkg.sv : all UVM classes of the APB testbench, in dependency order
// =============================================================================
`timescale 1ns/1ps
`include "uvm_macros.svh"

package apb_pkg;
  import uvm_pkg::*;

  // ======================= apb_seq_item.sv =======================
  // =============================================================================
  // apb_seq_item.sv : one APB transfer (request fields + observed response)
  // =============================================================================

  typedef enum {APB_VALID, APB_UNALIGNED, APB_OUT_OF_RANGE} apb_addr_kind_e;

  class apb_seq_item extends uvm_sequence_item;
    `uvm_object_utils(apb_seq_item)

    // ---------------- Request (randomized by sequences) ----------------
    rand bit [7:0]        addr;
    rand bit              write;
    rand bit [31:0]       wdata;
    rand int unsigned     idle_cycles;   // idle cycles before SETUP (0 = back-to-back)
    rand apb_addr_kind_e  kind;          // what kind of address to generate

    // ---------------- Response (filled by driver / monitor) ----------------
    bit [31:0]   rdata;
    bit          slverr;
    int unsigned wait_cycles;            // number of cycles PREADY was low in ACCESS
    bit          back_to_back;           // monitor: SETUP came right after the previous transfer

    // ---------------- Constraints ----------------
    // kind and addr are tied both ways, so a sequence may pin either one
    constraint c_kind_def {
      (kind == APB_VALID)        <-> (addr <= 8'h1C && addr[1:0] == 2'b00);
      (kind == APB_UNALIGNED)    <-> (addr[1:0] != 2'b00);
      (kind == APB_OUT_OF_RANGE) <-> (addr >  8'h1C && addr[1:0] == 2'b00);
    }
    constraint c_kind_dist {
      kind dist {APB_VALID := 85, APB_UNALIGNED := 5, APB_OUT_OF_RANGE := 10};
    }
    constraint c_idle {
      idle_cycles inside {[0:4]};
      idle_cycles dist {0 := 50, [1:4] :/ 50};
    }
    // Reads and writes 50/50. Direction is chosen first; otherwise the solver
    // picks write and wdata together, and because reads force wdata == 0 (a
    // low-weight value in the dist) almost every item became a write.
    constraint c_dir {
      write dist {1'b0 := 50, 1'b1 := 50};
      solve write before wdata;
    }
    // Interesting data patterns appear often; reads carry no write data
    constraint c_wdata {
      !write -> wdata == 32'h0;
       write -> wdata dist {32'h0000_0000 := 5, 32'hFFFF_FFFF := 5, 32'h5555_5555 := 5,
                            32'hAAAA_AAAA := 5, [32'h0000_0001 : 32'hFFFF_FFFE] :/ 80};
    }

    function new(string name = "apb_seq_item");
      super.new(name);
    endfunction

    // ---------------- Helpers (written by hand instead of field macros) ----------------
    virtual function string convert2string();
      return $sformatf("%s addr=0x%02h wdata=0x%08h | rdata=0x%08h slverr=%0b waits=%0d idle=%0d b2b=%0b",
                       write ? "WR" : "RD", addr, wdata, rdata, slverr, wait_cycles,
                       idle_cycles, back_to_back);
    endfunction

    virtual function void do_copy(uvm_object rhs);
      apb_seq_item rhs_;
      if (!$cast(rhs_, rhs)) `uvm_fatal("COPY", "Cast failed in do_copy")
      super.do_copy(rhs);
      addr         = rhs_.addr;
      write        = rhs_.write;
      wdata        = rhs_.wdata;
      idle_cycles  = rhs_.idle_cycles;
      kind         = rhs_.kind;
      rdata        = rhs_.rdata;
      slverr       = rhs_.slverr;
      wait_cycles  = rhs_.wait_cycles;
      back_to_back = rhs_.back_to_back;
    endfunction

    virtual function bit do_compare(uvm_object rhs, uvm_comparer comparer);
      apb_seq_item rhs_;
      if (!$cast(rhs_, rhs)) return 0;
      return super.do_compare(rhs, comparer) &&
             addr   == rhs_.addr   && write  == rhs_.write &&
             wdata  == rhs_.wdata  && rdata  == rhs_.rdata &&
             slverr == rhs_.slverr;
    endfunction

  endclass


  // ======================= apb_driver.sv =======================
  // =============================================================================
  // apb_driver.sv : turns apb_seq_items into APB pin activity (acts as the master)
  // =============================================================================

  class apb_driver extends uvm_driver #(apb_seq_item);
    `uvm_component_utils(apb_driver)

    virtual apb_if vif;
    localparam int unsigned MAX_WAIT = 16;   // safety net: fatal if PREADY never comes

    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      if (!uvm_config_db#(virtual apb_if)::get(this, "", "vif", vif))
        `uvm_fatal("NOVIF", "apb_driver: virtual interface 'vif' not found in config_db")
    endfunction

    task run_phase(uvm_phase phase);
      time t_edge;

      drive_idle();
      wait (vif.PRESETn === 1'b1);
      @(vif.drv_cb);

      forever begin
        t_edge = $time;                        // we are just after a clock edge
        seq_item_port.get_next_item(req);
        if ($time != t_edge) @(vif.drv_cb);    // item arrived later: line up with the next edge

        drive_transfer(req);                   // returns just after the completing edge

        // Default for the next cycle is IDLE. If the sequence hands over another
        // item in this same time step, its SETUP assignments come later and win
        // (last non-blocking assignment wins), giving a back-to-back transfer.
        drive_idle();
        `uvm_info("DRV", req.convert2string(), UVM_HIGH)
        seq_item_port.item_done();
      end
    endtask

    // IDLE: PSEL and PENABLE low
    task drive_idle();
      vif.PSEL    <= 1'b0;
      vif.PENABLE <= 1'b0;
    endtask

    // One APB transfer. Called right after a clock edge; returns on the edge
    // where the transfer completes (PSEL && PENABLE && PREADY sampled high).
    task drive_transfer(apb_seq_item tr);
      // Optional idle cycles before the transfer
      repeat (tr.idle_cycles) begin
        drive_idle();
        @(vif.drv_cb);
      end

      // SETUP phase: one cycle
      vif.PSEL    <= 1'b1;
      vif.PENABLE <= 1'b0;
      vif.PADDR   <= tr.addr;
      vif.PWRITE  <= tr.write;
      vif.PWDATA  <= tr.write ? tr.wdata : 32'h0;
      @(vif.drv_cb);

      // ACCESS phase: hold until PREADY
      vif.PENABLE <= 1'b1;
      @(vif.drv_cb);
      tr.wait_cycles = 0;
      while (vif.drv_cb.PREADY !== 1'b1) begin
        tr.wait_cycles++;
        if (tr.wait_cycles > MAX_WAIT)
          `uvm_fatal("DRV", $sformatf("PREADY stuck low for %0d cycles at addr 0x%02h", MAX_WAIT, tr.addr))
        @(vif.drv_cb);
      end

      // Completing edge: capture the response
      tr.rdata  = vif.drv_cb.PRDATA;
      tr.slverr = vif.drv_cb.PSLVERR;
    endtask

  endclass


  // ======================= apb_monitor.sv =======================
  // =============================================================================
  // apb_monitor.sv : passive observer. Rebuilds each completed transfer from the
  // pins and broadcasts it to the scoreboard and coverage through an analysis port.
  // =============================================================================

  class apb_monitor extends uvm_monitor;
    `uvm_component_utils(apb_monitor)

    virtual apb_if vif;
    uvm_analysis_port #(apb_seq_item) ap;

    int unsigned n_observed;
    localparam int unsigned MAX_WAIT = 16;

    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      ap = new("ap", this);
      if (!uvm_config_db#(virtual apb_if)::get(this, "", "vif", vif))
        `uvm_fatal("NOVIF", "apb_monitor: virtual interface 'vif' not found in config_db")
    endfunction

    task run_phase(uvm_phase phase);
      apb_seq_item tr;
      int unsigned idle_count = 0;
      bit          first      = 1;

      forever begin
        @(vif.mon_cb);

        if (vif.mon_cb.PRESETn !== 1'b1) begin
          idle_count = 0;
          first      = 1;
        end
        else if (vif.mon_cb.PSEL && !vif.mon_cb.PENABLE) begin
          // SETUP cycle seen: record the request
          tr = apb_seq_item::type_id::create("tr");
          tr.addr         = vif.mon_cb.PADDR;
          tr.write        = vif.mon_cb.PWRITE;
          tr.wdata        = vif.mon_cb.PWDATA;
          tr.idle_cycles  = idle_count;
          tr.back_to_back = !first && (idle_count == 0);
          tr.wait_cycles  = 0;

          // ACCESS: count wait states until the completing cycle
          @(vif.mon_cb);
          while (!(vif.mon_cb.PSEL && vif.mon_cb.PENABLE && vif.mon_cb.PREADY)) begin
            tr.wait_cycles++;
            if (tr.wait_cycles > MAX_WAIT) begin
              `uvm_error("MON", $sformatf("No completion after %0d cycles at addr 0x%02h", MAX_WAIT, tr.addr))
              break;
            end
            @(vif.mon_cb);
          end

          tr.rdata  = vif.mon_cb.PRDATA;
          tr.slverr = vif.mon_cb.PSLVERR;
          n_observed++;
          `uvm_info("MON", tr.convert2string(), UVM_HIGH)
          ap.write(tr);

          idle_count = 0;
          first      = 0;
        end
        else if (!vif.mon_cb.PSEL) begin
          idle_count++;
        end
      end
    endtask

  endclass


  // ======================= apb_agent.sv =======================
  // =============================================================================
  // apb_agent.sv : sequencer + driver + monitor. Active by default; a passive
  // agent (monitor only) can watch an APB bus driven by something else.
  // =============================================================================

  typedef uvm_sequencer #(apb_seq_item) apb_sequencer;

  class apb_agent extends uvm_agent;
    `uvm_component_utils(apb_agent)

    apb_sequencer sqr;
    apb_driver    drv;
    apb_monitor   mon;

    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      mon = apb_monitor::type_id::create("mon", this);
      if (get_is_active() == UVM_ACTIVE) begin
        sqr = apb_sequencer::type_id::create("sqr", this);
        drv = apb_driver::type_id::create("drv", this);
      end
    endfunction

    function void connect_phase(uvm_phase phase);
      super.connect_phase(phase);
      if (get_is_active() == UVM_ACTIVE)
        drv.seq_item_port.connect(sqr.seq_item_export);
    endfunction

  endclass


  // ======================= apb_reg_model.sv =======================
  // =============================================================================
  // apb_reg_model.sv : reference model of the register block (pure SystemVerilog,
  // no timing). The scoreboard asks it what the DUT should do for each transfer.
  // =============================================================================

  class apb_reg_model;

    localparam bit [31:0] ID_VALUE = 32'hA0B1C2D3;

    bit [31:0] ctrl, data[4], scratch;
    bit        last_err;
    int        default_wait;

    function new(int default_wait = 0);
      this.default_wait = default_wait;
      reset();
    endfunction

    function void reset();
      ctrl     = {29'b0, 2'(default_wait), 1'b0};
      scratch  = 32'h0;
      last_err = 1'b0;
      foreach (data[i]) data[i] = 32'h0;
    endfunction

    // Address classification
    static function bit is_valid(bit [7:0] addr);
      return (addr[1:0] == 2'b00) && (addr <= 8'h1C);
    endfunction

    static function bit is_ro(bit [7:0] addr);
      return (addr == 8'h04) || (addr == 8'h1C);
    endfunction

    function bit expect_error(bit [7:0] addr, bit write);
      return !is_valid(addr) || (write && is_ro(addr));
    endfunction

    // Wait states the DUT must insert for the next transfer
    function int unsigned wait_states();
      return (ctrl[2:1] == 2'd3) ? 2 : ctrl[2:1];
    endfunction

    function bit [31:0] read(bit [7:0] addr);
      case (addr)
        8'h00:   return ctrl;
        8'h04:   return {30'b0, last_err, ctrl[0]};
        8'h08:   return data[0];
        8'h0C:   return data[1];
        8'h10:   return data[2];
        8'h14:   return data[3];
        8'h18:   return scratch;
        8'h1C:   return ID_VALUE;
        default: return 32'h0;
      endcase
    endfunction

    // Apply a completed transfer to the model
    function void update(bit [7:0] addr, bit write, bit [31:0] wdata);
      bit err = expect_error(addr, write);
      if (write && !err) begin
        case (addr)
          8'h00: ctrl    = wdata;
          8'h08: data[0] = wdata;
          8'h0C: data[1] = wdata;
          8'h10: data[2] = wdata;
          8'h14: data[3] = wdata;
          8'h18: scratch = wdata;
          default: ;
        endcase
      end
      last_err = err;
    endfunction

  endclass


  // ======================= apb_scoreboard.sv =======================
  // =============================================================================
  // apb_scoreboard.sv : checks every transfer the monitor reports against the
  // reference model: read data, PSLVERR and the number of wait states.
  // =============================================================================

  class apb_scoreboard extends uvm_scoreboard;
    `uvm_component_utils(apb_scoreboard)

    uvm_analysis_imp #(apb_seq_item, apb_scoreboard) imp;
    apb_reg_model model;

    int unsigned n_checked, n_reads, n_writes, n_err_resp, n_mismatch;

    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
      int default_wait = 0;
      super.build_phase(phase);
      imp = new("imp", this);
      void'(uvm_config_db#(int)::get(this, "", "default_wait", default_wait));
      model = new(default_wait);
    endfunction

    // Called by the monitor's analysis port for every completed transfer
    function void write(apb_seq_item tr);
      bit          exp_err   = model.expect_error(tr.addr, tr.write);
      int unsigned exp_waits = model.wait_states();
      bit [31:0]   exp_rdata = (tr.write || exp_err) ? 32'h0 : model.read(tr.addr);
      bit          ok        = 1;

      n_checked++;
      if (tr.write) n_writes++; else n_reads++;
      if (tr.slverr) n_err_resp++;

      if (tr.slverr !== exp_err) begin
        ok = 0;
        `uvm_error("SCB", $sformatf("PSLVERR mismatch: exp %0b | %s", exp_err, tr.convert2string()))
      end
      if (!tr.write && tr.rdata !== exp_rdata) begin
        ok = 0;
        `uvm_error("SCB", $sformatf("PRDATA mismatch: exp 0x%08h | %s", exp_rdata, tr.convert2string()))
      end
      if (tr.wait_cycles != exp_waits) begin
        ok = 0;
        `uvm_error("SCB", $sformatf("Wait-state mismatch: exp %0d | %s", exp_waits, tr.convert2string()))
      end
      if (!ok) n_mismatch++;
      else `uvm_info("SCB", {"OK   ", tr.convert2string()}, UVM_HIGH)

      model.update(tr.addr, tr.write, tr.wdata);
    endfunction

    function void report_phase(uvm_phase phase);
      super.report_phase(phase);
      `uvm_info("SCB", $sformatf(
        "Scoreboard: %0d transfers checked (%0d reads, %0d writes, %0d error responses), %0d mismatches",
        n_checked, n_reads, n_writes, n_err_resp, n_mismatch), UVM_NONE)
    endfunction

  endclass


  // ======================= apb_coverage.sv =======================
  // =============================================================================
  // apb_coverage.sv : functional coverage of what the monitor observed
  // =============================================================================

  class apb_coverage extends uvm_subscriber #(apb_seq_item);
    `uvm_component_utils(apb_coverage)

    apb_seq_item tr;
    int  reg_sel;      // 0..7 = register index, 8 = unaligned, 9 = out of range
    int  resp_kind;    // 0 = OKAY, 1 = RO write error, 2 = unaligned error, 3 = out-of-range error
    bit  prev_write;
    bit [1:0] b2b_pair; // {previous direction, this direction} for back-to-back transfers

    covergroup apb_cg;
      option.per_instance = 1;

      cp_reg: coverpoint reg_sel {
        bins CTRL         = {0};
        bins STATUS       = {1};
        bins DATA0        = {2};
        bins DATA1        = {3};
        bins DATA2        = {4};
        bins DATA3        = {5};
        bins SCRATCH      = {6};
        bins ID           = {7};
        bins UNALIGNED    = {8};
        bins OUT_OF_RANGE = {9};
      }

      cp_dir: coverpoint tr.write {
        bins READ  = {0};
        bins WRITE = {1};
      }

      // Every register (and both invalid kinds) both read and written
      cx_reg_dir: cross cp_reg, cp_dir;

      cp_wait: coverpoint tr.wait_cycles {
        bins W0 = {0};
        bins W1 = {1};
        bins W2 = {2};
        illegal_bins TOO_LONG = {[3:$]};
      }

      cx_wait_dir: cross cp_wait, cp_dir;

      cp_resp: coverpoint resp_kind {
        bins OKAY             = {0};
        bins ERR_RO_WRITE     = {1};
        bins ERR_UNALIGNED    = {2};
        bins ERR_OUT_OF_RANGE = {3};
      }

      // Every kind of response at every wait-state setting
      cx_wait_resp: cross cp_wait, cp_resp;

      cp_b2b: coverpoint tr.back_to_back {
        bins WITH_GAP     = {0};
        bins BACK_TO_BACK = {1};
      }

      // Back-to-back direction changes
      cp_b2b_pair: coverpoint b2b_pair iff (tr.back_to_back) {
        bins RD_RD = {2'b00};
        bins RD_WR = {2'b01};
        bins WR_RD = {2'b10};
        bins WR_WR = {2'b11};
      }

      cp_wdata: coverpoint tr.wdata iff (tr.write) {
        bins ZEROS = {32'h0000_0000};
        bins ONES  = {32'hFFFF_FFFF};
        bins H5555 = {32'h5555_5555};
        bins HAAAA = {32'hAAAA_AAAA};
        bins OTHER = {[32'h0000_0001 : 32'hFFFF_FFFE]};
      }

      // STATUS.LAST_ERR read back as both 0 and 1
      cp_status_last_err: coverpoint tr.rdata[1] iff (!tr.write && reg_sel == 1 && !tr.slverr) {
        bins CLEAR = {0};
        bins SET   = {1};
      }
    endgroup

    function new(string name, uvm_component parent);
      super.new(name, parent);
      apb_cg = new();
    endfunction

    function void write(apb_seq_item t);
      tr = t;

      if (t.addr[1:0] != 2'b00)  reg_sel = 8;
      else if (t.addr > 8'h1C)   reg_sel = 9;
      else                       reg_sel = int'(t.addr[4:2]);

      if (!t.slverr)             resp_kind = 0;
      else if (reg_sel == 8)     resp_kind = 2;
      else if (reg_sel == 9)     resp_kind = 3;
      else                       resp_kind = 1;

      b2b_pair = {prev_write, t.write};
      apb_cg.sample();
      prev_write = t.write;
    endfunction

    function void report_phase(uvm_phase phase);
      super.report_phase(phase);
      `uvm_info("COV", $sformatf({"\n  Functional coverage (overall) : %6.2f%%",
                                  "\n    cp_reg                       : %6.2f%%",
                                  "\n    cx_reg_dir                   : %6.2f%%",
                                  "\n    cp_wait                      : %6.2f%%",
                                  "\n    cx_wait_dir                  : %6.2f%%",
                                  "\n    cp_resp                      : %6.2f%%",
                                  "\n    cx_wait_resp                 : %6.2f%%",
                                  "\n    cp_b2b                       : %6.2f%%",
                                  "\n    cp_b2b_pair                  : %6.2f%%",
                                  "\n    cp_wdata                     : %6.2f%%",
                                  "\n    cp_status_last_err           : %6.2f%%"},
        apb_cg.get_inst_coverage(),
        apb_cg.cp_reg.get_inst_coverage(),
        apb_cg.cx_reg_dir.get_inst_coverage(),
        apb_cg.cp_wait.get_inst_coverage(),
        apb_cg.cx_wait_dir.get_inst_coverage(),
        apb_cg.cp_resp.get_inst_coverage(),
        apb_cg.cx_wait_resp.get_inst_coverage(),
        apb_cg.cp_b2b.get_inst_coverage(),
        apb_cg.cp_b2b_pair.get_inst_coverage(),
        apb_cg.cp_wdata.get_inst_coverage(),
        apb_cg.cp_status_last_err.get_inst_coverage()), UVM_NONE)
    endfunction

  endclass


  // ======================= apb_env.sv =======================
  // =============================================================================
  // apb_env.sv : agent + scoreboard + coverage, wired together
  // =============================================================================

  class apb_env extends uvm_env;
    `uvm_component_utils(apb_env)

    apb_agent      agent;
    apb_scoreboard scb;
    apb_coverage   cov;

    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      agent = apb_agent::type_id::create("agent", this);
      scb   = apb_scoreboard::type_id::create("scb", this);
      cov   = apb_coverage::type_id::create("cov", this);
    endfunction

    // One monitor, two listeners: the analysis port broadcasts to both
    function void connect_phase(uvm_phase phase);
      super.connect_phase(phase);
      agent.mon.ap.connect(scb.imp);
      agent.mon.ap.connect(cov.analysis_export);
    endfunction

  endclass


  // ======================= apb_sequences.sv =======================
  // =============================================================================
  // apb_sequences.sv : stimulus. Each sequence describes WHAT to do; the driver
  // knows HOW to do it on the pins.
  // =============================================================================

  // -----------------------------------------------------------------------------
  // Base sequence: helper tasks used by all the others
  // -----------------------------------------------------------------------------
  class apb_base_seq extends uvm_sequence #(apb_seq_item);
    `uvm_object_utils(apb_base_seq)

    function new(string name = "apb_base_seq");
      super.new(name);
    endfunction

    task do_write(bit [7:0] a, bit [31:0] d, int unsigned idle = 0);
      apb_seq_item tr = apb_seq_item::type_id::create("tr");
      start_item(tr);
      if (!tr.randomize() with { addr == local::a; write == 1; wdata == local::d;
                                 idle_cycles == local::idle; })
        `uvm_fatal("RAND", "do_write randomize failed")
      finish_item(tr);
    endtask

    task do_read(bit [7:0] a, int unsigned idle = 0);
      apb_seq_item tr = apb_seq_item::type_id::create("tr");
      start_item(tr);
      if (!tr.randomize() with { addr == local::a; write == 0; idle_cycles == local::idle; })
        `uvm_fatal("RAND", "do_read randomize failed")
      finish_item(tr);
    endtask

    // One fully random transfer of a given address kind
    task do_random(apb_addr_kind_e k);
      apb_seq_item tr = apb_seq_item::type_id::create("tr");
      start_item(tr);
      if (!tr.randomize() with { kind == local::k; })
        `uvm_fatal("RAND", "do_random randomize failed")
      finish_item(tr);
    endtask

    task read_all_regs();
      for (int unsigned a = 0; a <= 'h1C; a += 4) do_read(a[7:0], $urandom_range(0, 2));
    endtask
  endclass

  // -----------------------------------------------------------------------------
  // 1. Read every register straight after reset (checks reset values)
  // -----------------------------------------------------------------------------
  class apb_reset_check_seq extends apb_base_seq;
    `uvm_object_utils(apb_reset_check_seq)
    function new(string name = "apb_reset_check_seq"); super.new(name); endfunction
    task body();
      read_all_regs();
    endtask
  endclass

  // -----------------------------------------------------------------------------
  // 2. Write every RW register, then read all eight back
  // -----------------------------------------------------------------------------
  class apb_write_read_all_seq extends apb_base_seq;
    `uvm_object_utils(apb_write_read_all_seq)
    function new(string name = "apb_write_read_all_seq"); super.new(name); endfunction
    task body();
      bit [7:0] rw_addrs[$] = '{8'h00, 8'h08, 8'h0C, 8'h10, 8'h14, 8'h18};
      foreach (rw_addrs[i]) do_write(rw_addrs[i], $urandom, $urandom_range(0, 2));
      read_all_regs();
    endtask
  endclass

  // -----------------------------------------------------------------------------
  // 3. Wait states: for each CTRL.WAIT_SEL value (0..3) run good transfers and
  //    every kind of error response
  // -----------------------------------------------------------------------------
  class apb_wait_state_seq extends apb_base_seq;
    `uvm_object_utils(apb_wait_state_seq)
    function new(string name = "apb_wait_state_seq"); super.new(name); endfunction
    task body();
      for (int unsigned ws = 0; ws < 4; ws++) begin
        do_write(8'h00, (ws << 1) | $urandom_range(0, 1));   // CTRL: WAIT_SEL and EN
        do_write(8'h08, $urandom);
        do_read (8'h08);
        do_read (8'h04, 1);
        do_write(8'h1C, $urandom);                         // RO write error
        do_read (8'h06);                                   // unaligned error
        do_write(8'h40, $urandom, 1);                      // out-of-range error
        repeat (6) do_random(APB_VALID);
      end
    endtask
  endclass

  // -----------------------------------------------------------------------------
  // 4. Fully random traffic (address kinds follow the item's dist constraint)
  // -----------------------------------------------------------------------------
  class apb_random_seq extends apb_base_seq;
    `uvm_object_utils(apb_random_seq)
    int unsigned num_items = 1000;   // tests may change this before start()
    function new(string name = "apb_random_seq"); super.new(name); endfunction
    task body();
      repeat (num_items) begin
        apb_seq_item tr = apb_seq_item::type_id::create("tr");
        start_item(tr);
        if (!tr.randomize()) `uvm_fatal("RAND", "random item randomize failed")
        finish_item(tr);
      end
    endtask
  endclass

  // -----------------------------------------------------------------------------
  // 5. Back-to-back: no idle cycle between transfers, random directions
  // -----------------------------------------------------------------------------
  class apb_b2b_seq extends apb_base_seq;
    `uvm_object_utils(apb_b2b_seq)
    int unsigned num_items = 300;   // tests may change this before start()
    function new(string name = "apb_b2b_seq"); super.new(name); endfunction
    task body();
      repeat (num_items) begin
        apb_seq_item tr = apb_seq_item::type_id::create("tr");
        start_item(tr);
        if (!tr.randomize() with { idle_cycles == 0; kind == APB_VALID; })
          `uvm_fatal("RAND", "b2b randomize failed")
        finish_item(tr);
      end
    endtask
  endclass

  // -----------------------------------------------------------------------------
  // 6. Writes to read-only registers: must error and change nothing;
  //    STATUS.LAST_ERR must read back as 1, then 0
  // -----------------------------------------------------------------------------
  class apb_ro_write_seq extends apb_base_seq;
    `uvm_object_utils(apb_ro_write_seq)
    function new(string name = "apb_ro_write_seq"); super.new(name); endfunction
    task body();
      repeat (5) begin
        do_write(8'h04, $urandom);
        do_read (8'h04);            // LAST_ERR = 1
        do_read (8'h04);            // LAST_ERR = 0
        do_write(8'h1C, $urandom);
        do_read (8'h1C);            // ID unchanged
      end
    endtask
  endclass

  // -----------------------------------------------------------------------------
  // 7. Invalid addresses: unaligned and out of range, reads and writes
  // -----------------------------------------------------------------------------
  class apb_invalid_addr_seq extends apb_base_seq;
    `uvm_object_utils(apb_invalid_addr_seq)
    int unsigned num_items = 100;   // tests may change this before start()
    function new(string name = "apb_invalid_addr_seq"); super.new(name); endfunction
    task body();
      repeat (num_items) begin
        if ($urandom_range(0, 1) == 1) do_random(APB_UNALIGNED);
        else                      do_random(APB_OUT_OF_RANGE);
      end
      read_all_regs();              // nothing may have changed
    endtask
  endclass

  // -----------------------------------------------------------------------------
  // 8. Short waveform demo (about 12 transfers): 0, 1 and 2 wait states,
  //    back-to-back transfers and both kinds of error response, in a window
  //    small enough to view without zooming
  // -----------------------------------------------------------------------------
  class apb_wave_demo_seq extends apb_base_seq;
    `uvm_object_utils(apb_wave_demo_seq)
    function new(string name = "apb_wave_demo_seq"); super.new(name); endfunction
    task body();
      // 0 wait states (reset value of CTRL)
      do_read (8'h1C, 1);                 // ID = 0xA0B1C2D3
      do_write(8'h08, 32'h1234_5678, 1);  // DATA0
      do_read (8'h08, 0);                 // back-to-back read of DATA0
      // 1 wait state
      do_write(8'h00, 32'h0000_0002, 2);  // CTRL.WAIT_SEL = 1
      do_write(8'h0C, 32'hCAFE_F00D, 1);  // DATA1
      do_read (8'h0C, 0);                 // back-to-back read of DATA1
      // 2 wait states and error responses
      do_write(8'h00, 32'h0000_0004, 2);  // CTRL.WAIT_SEL = 2
      do_write(8'h10, 32'hA5A5_5A5A, 1);  // DATA2
      do_read (8'h10, 0);                 // back-to-back read of DATA2
      do_write(8'h1C, 32'hFFFF_FFFF, 1);  // write to read-only ID: PSLVERR
      do_read (8'h06, 1);                 // unaligned address: PSLVERR
      do_read (8'h04, 0);                 // STATUS: LAST_ERR = 1
    endtask
  endclass


  // ======================= apb_tests.sv =======================
  // =============================================================================
  // apb_tests.sv : tests. Pick one with +UVM_TESTNAME=<name>
  //   apb_smoke_test   reset values + write/read every register
  //   apb_random_test  wait states + back-to-back + random traffic
  //   apb_error_test   read-only writes + invalid addresses
  //   apb_full_test    everything above in one run (used for coverage closure)
  //   apb_wave_test    about 12 transfers, for waveform screenshots
  // =============================================================================

  // -----------------------------------------------------------------------------
  // Base test: builds the environment and prints PASS/FAIL at the end
  // -----------------------------------------------------------------------------
  class apb_base_test extends uvm_test;
    `uvm_component_utils(apb_base_test)

    apb_env env;

    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      env = apb_env::type_id::create("env", this);
    endfunction

    function void end_of_elaboration_phase(uvm_phase phase);
      super.end_of_elaboration_phase(phase);
      uvm_top.print_topology();
    endfunction

    task run_phase(uvm_phase phase);
      // Drain time: after the last objection drops, wait 100 ns so the final
      // transfer reaches the monitor and scoreboard before run_phase ends
      phase.get_objection().set_drain_time(this, 100ns);
      phase.raise_objection(this);
      run_sequences();
      phase.drop_objection(this);
    endtask

    // Overridden by each test
    virtual task run_sequences();
    endtask

    function void report_phase(uvm_phase phase);
      uvm_report_server svr = uvm_report_server::get_server();
      int n_err = svr.get_severity_count(UVM_ERROR) + svr.get_severity_count(UVM_FATAL);
      super.report_phase(phase);
      if (n_err == 0 && env.scb.n_checked > 0)
        `uvm_info("RESULT", $sformatf("\n\n*** TEST PASSED: %s (%0d transfers checked) ***\n",
                                      get_type_name(), env.scb.n_checked), UVM_NONE)
      else
        `uvm_info("RESULT", $sformatf("\n\n*** TEST FAILED: %s (%0d UVM errors) ***\n",
                                      get_type_name(), n_err), UVM_NONE)
    endfunction
  endclass

  // -----------------------------------------------------------------------------
  class apb_smoke_test extends apb_base_test;
    `uvm_component_utils(apb_smoke_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction

    task run_sequences();
      apb_reset_check_seq    rst_seq = apb_reset_check_seq::type_id::create("rst_seq");
      apb_write_read_all_seq wr_seq  = apb_write_read_all_seq::type_id::create("wr_seq");
      rst_seq.start(env.agent.sqr);
      wr_seq.start(env.agent.sqr);
    endtask
  endclass

  // -----------------------------------------------------------------------------
  class apb_random_test extends apb_base_test;
    `uvm_component_utils(apb_random_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction

    task run_sequences();
      apb_wait_state_seq ws_seq   = apb_wait_state_seq::type_id::create("ws_seq");
      apb_b2b_seq        b2b_seq  = apb_b2b_seq::type_id::create("b2b_seq");
      apb_random_seq     rand_seq = apb_random_seq::type_id::create("rand_seq");
      rand_seq.num_items = 2000;
      ws_seq.start(env.agent.sqr);
      b2b_seq.start(env.agent.sqr);
      rand_seq.start(env.agent.sqr);
    endtask
  endclass

  // -----------------------------------------------------------------------------
  class apb_error_test extends apb_base_test;
    `uvm_component_utils(apb_error_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction

    task run_sequences();
      apb_ro_write_seq     ro_seq  = apb_ro_write_seq::type_id::create("ro_seq");
      apb_invalid_addr_seq inv_seq = apb_invalid_addr_seq::type_id::create("inv_seq");
      ro_seq.start(env.agent.sqr);
      inv_seq.start(env.agent.sqr);
    endtask
  endclass

  // -----------------------------------------------------------------------------
  class apb_full_test extends apb_base_test;
    `uvm_component_utils(apb_full_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction

    task run_sequences();
      apb_reset_check_seq    rst_seq  = apb_reset_check_seq::type_id::create("rst_seq");
      apb_write_read_all_seq wr_seq   = apb_write_read_all_seq::type_id::create("wr_seq");
      apb_wait_state_seq     ws_seq   = apb_wait_state_seq::type_id::create("ws_seq");
      apb_b2b_seq            b2b_seq  = apb_b2b_seq::type_id::create("b2b_seq");
      apb_ro_write_seq       ro_seq   = apb_ro_write_seq::type_id::create("ro_seq");
      apb_invalid_addr_seq   inv_seq  = apb_invalid_addr_seq::type_id::create("inv_seq");
      apb_random_seq         rand_seq = apb_random_seq::type_id::create("rand_seq");
      apb_reset_check_seq    end_seq  = apb_reset_check_seq::type_id::create("end_seq");
      rand_seq.num_items = 3000;

      rst_seq.start(env.agent.sqr);
      wr_seq.start(env.agent.sqr);
      ws_seq.start(env.agent.sqr);
      b2b_seq.start(env.agent.sqr);
      ro_seq.start(env.agent.sqr);
      inv_seq.start(env.agent.sqr);
      rand_seq.start(env.agent.sqr);
      end_seq.start(env.agent.sqr);   // final read of all registers
    endtask
  endclass

  // -----------------------------------------------------------------------------
  // Short test for waveform screenshots (about 0.6 us of bus activity)
  class apb_wave_test extends apb_base_test;
    `uvm_component_utils(apb_wave_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction

    task run_sequences();
      apb_wave_demo_seq demo_seq = apb_wave_demo_seq::type_id::create("demo_seq");
      demo_seq.start(env.agent.sqr);
    endtask
  endclass

endpackage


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
