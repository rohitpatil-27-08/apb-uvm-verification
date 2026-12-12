# Build EDA Playground paste files from the modular sources
import re, pathlib
root = pathlib.Path(__file__).resolve().parent.parent
uvm = root / "tb/uvm"
hdr = ("// AUTO-GENERATED for EDA Playground from tb/uvm/*.sv -- edit the source files, not this one.\n"
       "// EDA Playground settings: UVM 1.2, SystemVerilog, Synopsys VCS (or Cadence Xcelium / Aldec Riviera-PRO)\n"
       "// Run options: +UVM_TESTNAME=apb_full_test   (or apb_smoke_test / apb_random_test / apb_error_test)\n\n")
pkg = (uvm / "apb_pkg.sv").read_text()
def inline(m):
    name = m.group(1)
    body = (uvm / name).read_text()
    return f"\n  // ======================= {name} =======================\n" + \
           "\n".join(("  " + l if l.strip() else l) for l in body.splitlines()) + "\n"
pkg = re.sub(r'^\s*`include "(apb_[a-z_]+\.sv)"\s*$', inline, pkg, flags=re.M)
tb = hdr + (uvm / "apb_if.sv").read_text() + "\n\n" + pkg + "\n\n" + (uvm / "tb_top.sv").read_text()
(root / "eda_playground/testbench.sv").write_text(tb)
design = ("// AUTO-GENERATED copy of rtl/apb_slave.sv for EDA Playground\n"
          "// Bug injection: add +define+BUG_<NAME> to the compile options (see docs/spec.md section 7)\n\n"
          + (root / "rtl/apb_slave.sv").read_text())
(root / "eda_playground/design.sv").write_text(design)
print("testbench.sv lines:", tb.count("\n"), " design.sv lines:", design.count("\n"))
