# ============================================================================
# proc.mk  --  unit build/sim for the `proc` module
# Invoked from the repo root as:  make rtl-proc / rtl-proc-test / rtl-proc-run
# Run directly with:              make -C rtl/proc -f proc.mk test
# Recipe lines use TABS (make requirement); everything else is 2-space.
# ============================================================================
# # Extra plusargs forwarded verbatim to vvp. Quote them, or make will read the
# second one as a goal:
# make -C rtl/proc -f proc.mk run PLUSARGS="+cycles=2000 +noregs"
PLUSARGS ?=

IVERILOG := iverilog
VVP      := vvp
SURFER   := surfer
FLAGS    := -g2012 -Wall

SRC_DIR := src
TB_DIR  := tb
BUILD   := build
VVP_DIR := $(BUILD)/vvp
VCD_DIR := $(BUILD)/vcd

IVERILOG_VPI := iverilog-vpi
VPI_SRC := ../uart/vpi/uart_vpi.c
VPI_LIB := $(BUILD)/uart_vpi.vpi
VPI_RUN := -M $(BUILD) -m uart_vpi

MODULE  := proc
TB      := $(MODULE)_tb

# Own RTL + any cross-module RTL this module instantiates (none here).
SOURCES := $(SRC_DIR)/$(MODULE).v
DEPS := $(wildcard \
	../add4/src/*.v \
	../mux2x1_32/src/*.v \
	../program_counter/src/*.v \
	../instruction_mem/src/*.v \
	../regfile/src/*.v \
	../immdataext/src/immdataext.v \
	../cu/src/cu.v \
	../alu/src/alu.v \
	../alu_control/src/alu_control.v \
	../data_mem/src/data_mem.v \
	../branch_unit/src/branch_unit.v \
	../forwarding_unit/src/forwarding_unit.v \
	../hazard_detection_unit/src/hazard_detection_unit.v \
	../mem_wrapper/src/mem_wrapper.v \
	../uart/src/uart_top.v \
	../uart/src/uart_rx.v \
	../uart/src/uart_tx.v \
	../unified_memory/src/unified_memory.v \
	../vram/src/vram.v \
	../branch_predictor/src/branch_predictor.v \
	../uart/tb/uart_host.v \
	../alu_mult/src/alu_mult.v \
	../div_iter/src/div_iter.v)
TBENCH  := $(TB_DIR)/$(TB).v
INCLUDE_PATHS :=  -I../instruction_mem/src \
                  -I../uart/src


OUT  := $(VVP_DIR)/$(TB).vvp
WAVE := $(VCD_DIR)/$(TB).vcd

.PHONY: all test run clean console
all: $(OUT) $(VPI_LIB)

$(VPI_LIB): $(VPI_SRC)
	@mkdir -p $(BUILD)
	cd $(BUILD) && $(IVERILOG_VPI) ../$(VPI_SRC) --name=uart_vpi

$(OUT): $(SOURCES) $(DEPS) $(TBENCH)
	python3 ../../software/imem_depth.py ../../software/rom/program.hex --pow2 --out ../instruction_mem/src/imem_params.vh
	@mkdir -p $(VVP_DIR) $(VCD_DIR)
	$(IVERILOG) $(FLAGS) $(INCLUDE_PATHS) -o $@ $(SOURCES) $(DEPS) $(TBENCH)

test: all
	@mkdir -p $(VCD_DIR)
	printf 'X' | $(VVP) $(VPI_RUN) $(OUT) +dump $(PLUSARGS)
	$(SURFER) $(WAVE) >/dev/null 2>&1

run: all
	$(VVP) $(VPI_RUN) $(OUT) $(PLUSARGS)

console: all
	$(VVP) $(VPI_RUN) $(OUT) $(PLUSARGS)

clean:
	rm -rf $(BUILD)
