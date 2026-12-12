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
