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
