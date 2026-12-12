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
