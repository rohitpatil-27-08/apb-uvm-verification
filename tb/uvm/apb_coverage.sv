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
