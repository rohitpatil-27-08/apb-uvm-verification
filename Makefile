# =============================================================================
# apb-uvm-verification
#   make            directed sims (DEFAULT_WAIT 0,1,2) + bug injection + synthesis
#   make sim        directed testbench once (WAIT=0|1|2, default 0)
#   make bugs       directed testbench once per planted bug
#   make synth      Yosys synthesis check (no latches, cell count)
#   make eda        regenerate eda_playground/*.sv from the source files
#   make uvm        UVM test with a commercial simulator (SIM=vcs|xrun, TEST=...)
#   make clean
# Open-source tools needed: iverilog (12+), yosys, python3
# =============================================================================

RTL      := rtl/apb_slave.sv
DIR_TB   := tb/directed/tb_apb_slave.sv
UVM_SRC  := tb/uvm/apb_if.sv tb/uvm/apb_pkg.sv tb/uvm/tb_top.sv
BUILD    := build
WAIT     ?= 0
SIM      ?= vcs
TEST     ?= apb_full_test

.PHONY: all sim sim-all bugs synth eda uvm clean

all: sim-all bugs synth

$(BUILD):
	@mkdir -p $(BUILD)

sim: | $(BUILD)
	iverilog -g2012 -Ptb_apb_slave.DEFAULT_WAIT=$(WAIT) -o $(BUILD)/sim_dir $(RTL) $(DIR_TB)
	cd $(BUILD) && vvp -n sim_dir | tee sim_wait$(WAIT).log
	@grep -q "TEST PASSED" $(BUILD)/sim_wait$(WAIT).log

sim-all:
	@for w in 0 1 2; do $(MAKE) --no-print-directory sim WAIT=$$w || exit 1; done

bugs: | $(BUILD)
	bash scripts/run_bug_injection.sh

synth: | $(BUILD)
	yosys -q -p "read_verilog -sv $(RTL); synth -top apb_slave; check -assert; tee -o $(BUILD)/yosys_stat.txt stat"
	@cat $(BUILD)/yosys_stat.txt

eda:
	python3 scripts/make_edaplayground.py

# UVM needs a commercial simulator (or EDA Playground, see docs/RUN.md)
uvm: | $(BUILD)
ifeq ($(SIM),vcs)
	cd $(BUILD) && vcs -full64 -sverilog -ntb_opts uvm-1.2 -timescale=1ns/1ps \
	  +incdir+../tb/uvm $(addprefix ../,$(RTL) $(UVM_SRC)) -l compile.log && \
	  ./simv +UVM_TESTNAME=$(TEST) -l sim.log
else ifeq ($(SIM),xrun)
	cd $(BUILD) && xrun -uvm -sv -timescale 1ns/1ps +incdir+../tb/uvm \
	  $(addprefix ../,$(RTL) $(UVM_SRC)) +UVM_TESTNAME=$(TEST) -l sim.log
else
	@echo "Unknown SIM=$(SIM) (use vcs or xrun)"; exit 1
endif

clean:
	rm -rf $(BUILD) *.vcd
