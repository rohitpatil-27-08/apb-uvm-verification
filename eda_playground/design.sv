// AUTO-GENERATED copy of rtl/apb_slave.sv for EDA Playground
// Bug injection: add +define+BUG_<NAME> to the compile options (see docs/spec.md section 7)

// =============================================================================
// apb_slave.sv : AMBA APB3 register-block slave
//   - 8 x 32-bit registers (CTRL, STATUS, DATA0-3, SCRATCH, ID)
//   - 0 to 2 wait states, selected at run time by CTRL[2:1]
//   - PSLVERR on unaligned / out-of-range address and on writes to RO registers
// See docs/spec.md for the full register map and design decisions.
//
// Bug-injection defines (verification demo only, see spec section 7):
//   BUG_RO_NO_ERR, BUG_DATA3_ALIAS, BUG_EXTRA_WAIT, BUG_SCRATCH_RESET,
//   BUG_PSLVERR_IDLE, BUG_UNALIGNED_OK
// =============================================================================
`timescale 1ns/1ps

module apb_slave #(
  parameter int          ADDR_W       = 8,
  parameter int          DEFAULT_WAIT = 0,            // reset value of CTRL[2:1]
  parameter logic [31:0] ID_VALUE     = 32'hA0B1C2D3
) (
  input  logic              PCLK,
  input  logic              PRESETn,     // active-low reset
  input  logic              PSEL,
  input  logic              PENABLE,
  input  logic              PWRITE,
  input  logic [ADDR_W-1:0] PADDR,
  input  logic [31:0]       PWDATA,
  output logic [31:0]       PRDATA,
  output logic              PREADY,
  output logic              PSLVERR
);

  // ---------------------------------------------------------------------------
  // Register offsets (byte addresses) and indices (PADDR[4:2])
  // ---------------------------------------------------------------------------
  localparam logic [ADDR_W-1:0] LAST_ADDR = 'h1C;

  localparam logic [2:0] IDX_CTRL    = 3'd0;  // 0x00 RW
  localparam logic [2:0] IDX_STATUS  = 3'd1;  // 0x04 RO
  localparam logic [2:0] IDX_DATA0   = 3'd2;  // 0x08 RW
  localparam logic [2:0] IDX_DATA1   = 3'd3;  // 0x0C RW
  localparam logic [2:0] IDX_DATA2   = 3'd4;  // 0x10 RW
  localparam logic [2:0] IDX_DATA3   = 3'd5;  // 0x14 RW
  localparam logic [2:0] IDX_SCRATCH = 3'd6;  // 0x18 RW
  localparam logic [2:0] IDX_ID      = 3'd7;  // 0x1C RO

  localparam logic [31:0] CTRL_RESET = {29'b0, 2'(DEFAULT_WAIT), 1'b0};
`ifdef BUG_SCRATCH_RESET
  localparam logic [31:0] SCRATCH_RESET = 32'hDEADBEEF;   // BUG: wrong reset value
`else
  localparam logic [31:0] SCRATCH_RESET = 32'h0;
`endif

  // ---------------------------------------------------------------------------
  // Storage
  // ---------------------------------------------------------------------------
  logic [31:0] ctrl_q;
  logic [31:0] data0_q, data1_q, data2_q, data3_q;
  logic [31:0] scratch_q;
  logic        last_err_q;   // STATUS[1]
  logic [1:0]  wait_cnt_q;   // remaining wait states of the current transfer

  // ---------------------------------------------------------------------------
  // Bus phase decode (IDLE / SETUP / ACCESS come from the master's PSEL/PENABLE)
  // ---------------------------------------------------------------------------
  logic setup_phase, access_phase, xfer_done;
  assign setup_phase  = PSEL & ~PENABLE;
  assign access_phase = PSEL &  PENABLE;

  // ---------------------------------------------------------------------------
  // Address decode
  // ---------------------------------------------------------------------------
  logic       addr_aligned, addr_in_range, addr_ok, addr_ro;
  logic [2:0] idx;

`ifdef BUG_UNALIGNED_OK
  assign addr_aligned  = 1'b1;                       // BUG: ignores PADDR[1:0]
`else
  assign addr_aligned  = (PADDR[1:0] == 2'b00);
`endif
  assign addr_in_range = (PADDR <= LAST_ADDR);
  assign addr_ok       = addr_aligned & addr_in_range;
  assign idx           = PADDR[4:2];
  assign addr_ro       = (idx == IDX_STATUS) | (idx == IDX_ID);

  // ---------------------------------------------------------------------------
  // Wait states: counter loaded in SETUP, counts down in ACCESS
  // ---------------------------------------------------------------------------
  logic [1:0] wait_sel;   // number of wait states for a new transfer (0..2)
  assign wait_sel = (ctrl_q[2:1] == 2'd3) ? 2'd2 : ctrl_q[2:1];

  always_ff @(posedge PCLK or negedge PRESETn) begin
    if (!PRESETn)
      wait_cnt_q <= 2'd0;
    else if (setup_phase)
`ifdef BUG_EXTRA_WAIT
      wait_cnt_q <= wait_sel + 2'd1;                  // BUG: one extra wait state
`else
      wait_cnt_q <= wait_sel;
`endif
    else if (access_phase && wait_cnt_q != 2'd0)
      wait_cnt_q <= wait_cnt_q - 2'd1;
  end

  assign PREADY    = access_phase & (wait_cnt_q == 2'd0);
  assign xfer_done = access_phase & PREADY;           // completing cycle

  // ---------------------------------------------------------------------------
  // Error response
  // ---------------------------------------------------------------------------
  logic err;
`ifdef BUG_RO_NO_ERR
  assign err = ~addr_ok;                              // BUG: RO writes not flagged
`else
  assign err = ~addr_ok | (PWRITE & addr_ro);
`endif

`ifdef BUG_PSLVERR_IDLE
  assign PSLVERR = (xfer_done & err) | (~PSEL & ctrl_q[0]);   // BUG: spurious error when idle
`else
  assign PSLVERR = xfer_done & err;
`endif

  // ---------------------------------------------------------------------------
  // Write path: registers change only on a completing, error-free write
  // ---------------------------------------------------------------------------
  logic       wr_en;
  logic [2:0] wr_idx;
  assign wr_en = xfer_done & PWRITE & ~err;
`ifdef BUG_DATA3_ALIAS
  assign wr_idx = (idx == IDX_DATA3) ? IDX_DATA2 : idx;   // BUG: DATA3 aliases DATA2
`else
  assign wr_idx = idx;
`endif

  always_ff @(posedge PCLK or negedge PRESETn) begin
    if (!PRESETn) begin
      ctrl_q    <= CTRL_RESET;
      data0_q <= 32'h0;
      data1_q <= 32'h0;
      data2_q <= 32'h0;
      data3_q <= 32'h0;
      scratch_q <= SCRATCH_RESET;
    end else if (wr_en) begin
      case (wr_idx)
        IDX_CTRL:    ctrl_q    <= PWDATA;
        IDX_DATA0:   data0_q <= PWDATA;
        IDX_DATA1:   data1_q <= PWDATA;
        IDX_DATA2:   data2_q <= PWDATA;
        IDX_DATA3:   data3_q <= PWDATA;
        IDX_SCRATCH: scratch_q <= PWDATA;
        default: ;                                    // STATUS, ID: read-only
      endcase
    end
  end

  // STATUS.LAST_ERR: result of the most recent completed transfer
  always_ff @(posedge PCLK or negedge PRESETn) begin
    if (!PRESETn)       last_err_q <= 1'b0;
    else if (xfer_done) last_err_q <= err;
  end

  // ---------------------------------------------------------------------------
  // Read path: PRDATA is driven only in the completing cycle of a good read
  // ---------------------------------------------------------------------------
  logic [31:0] rdata_mux;
  always_comb begin
    case (idx)
      IDX_CTRL:    rdata_mux = ctrl_q;
      IDX_STATUS:  rdata_mux = {30'b0, last_err_q, ctrl_q[0]};
      IDX_DATA0:   rdata_mux = data0_q;
      IDX_DATA1:   rdata_mux = data1_q;
      IDX_DATA2:   rdata_mux = data2_q;
      IDX_DATA3:   rdata_mux = data3_q;
      IDX_SCRATCH: rdata_mux = scratch_q;
      IDX_ID:      rdata_mux = ID_VALUE;
      default:     rdata_mux = 32'h0;
    endcase
  end

  assign PRDATA = (xfer_done & ~PWRITE & ~err) ? rdata_mux : 32'h0;

endmodule
