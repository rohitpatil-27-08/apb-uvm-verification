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
