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
