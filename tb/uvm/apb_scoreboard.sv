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
