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
