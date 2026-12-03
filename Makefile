# ============================================================================
# RISC-V-Proc-Proj  --  master Makefile
# RV32I-inspired processor, simulation only (iverilog + vvp + Surfer).
#
# RTL modules are auto-discovered: any rtl/<m>/<m>.mk is picked up. A module
# directory WITHOUT a .mk (e.g. rtl/proc, an unfinished stub) is ignored.
#
# Targets:
#   make                 list discovered modules + usage
#   make rtl-<m>         build  rtl/<m>
#   make rtl-<m>-test    build + run headless
#   make rtl-<m>-run     build + run + open waveform in Surfer
#   make rtl-<m>-clean   remove rtl/<m>/build
#   make test            build + run every module headless
#   make clean           clean every module (+ sim)
#   make prog PROG=<n>   assemble software/<n>.s -> program.hex, run on proc
#   make sim / sim-clean  delegate to sim/sim.mk (co-sim harness, WIP)
#
# Recipe lines use TABS; everything else is 2-space.
# ============================================================================
# Discover modules by the presence of rtl/<m>/<m>.mk (notdir of its parent).
PLUSARGS ?=
RTL_MODULES := $(notdir $(patsubst %/,%,$(dir $(wildcard rtl/*/*.mk))))
.PHONY: all list test clean sim sim-clean proc-console proc-screen proc-screen_only
all: list
list:
	@echo "RISC-V-Proc-Proj  --  discovered RTL modules:"
	@for m in $(RTL_MODULES); do echo "  - $$m"; done
	@echo ""
	@echo "Usage: "
	@echo "	make rtl-<m> | rtl-<m>-test | rtl-<m>-run | rtl-<m>-clean"
	@echo "	make                 list discovered modules + usage"
	@echo "	make rtl-<m>         build  rtl/<m>"
	@echo "	make rtl-<m>-test    build + run headless"
	@echo "	make rtl-<m>-run     build + run + open waveform in Surfer"
	@echo "	make rtl-<m>-clean   remove rtl/<m>/build"
	@echo "	make test            build + run every module headless"
	@echo "	make clean           clean every module (+ sim)"
	@echo "	make prog PROG=<n>   assemble software/<n>.s -> program.hex, run on proc"
	@echo "	make sim / sim-clean  delegate to sim/sim.mk (co-sim harness, WIP)"
# ---- per-module target generation ------------------------------------------
define RTL_RULES
.PHONY: rtl-$(1) rtl-$(1)-test rtl-$(1)-run rtl-$(1)-clean
rtl-$(1):
	@$$(MAKE) --no-print-directory -C rtl/$(1) -f $(1).mk all
rtl-$(1)-test:
	@$$(MAKE) --no-print-directory -C rtl/$(1) -f $(1).mk test PLUSARGS="$$(PLUSARGS)"
rtl-$(1)-run:
	@$$(MAKE) --no-print-directory -C rtl/$(1) -f $(1).mk run PLUSARGS="$$(PLUSARGS)"
rtl-$(1)-clean:
	@$$(MAKE) --no-print-directory -C rtl/$(1) -f $(1).mk clean
endef
$(foreach m,$(RTL_MODULES),$(eval $(call RTL_RULES,$(m))))
# ---- aggregate targets ------------------------------------------------------
test: $(addprefix run-test-,$(RTL_MODULES))
$(addprefix run-test-,$(RTL_MODULES)): run-test-%:
	@echo "==== [$*] ===="
	@$(MAKE) --no-print-directory -C rtl/$* -f $*.mk test
clean: $(addprefix run-clean-,$(RTL_MODULES)) sim-clean
$(addprefix run-clean-,$(RTL_MODULES)): run-clean-%:
	@$(MAKE) --no-print-directory -C rtl/$* -f $*.mk clean
# ---- program build + run ----------------------------------------------------
# Assemble a software/<PROG>.s test into program.hex, then run it on proc.
#   make prog PROG=addi_test
RISCV   := riscv64-elf-gcc
OBJCOPY := riscv64-elf-objcopy
SW_DIR  := software
ROM     := $(SW_DIR)/rom/program.hex
# rv32im since Phase 2: C code using / and % has no libgcc to fall back on
# (-nostdlib). For an rv32i baseline: make prog PROG=... ARCH="-march=rv32i -mabi=ilp32"
ARCH    := -march=rv32im -mabi=ilp32
LDFLAGS := -nostdlib -nostartfiles -Wl,-Ttext=0x0
PROG_TARGET := rtl-proc-test          # flip to rtl-proc-run for headless
.PHONY: prog
prog:
ifndef PROG
	$(error PROG not set. Usage: make prog PROG=<name>  for software/<name>.{s,c})
endif
	@if [ -f $(SW_DIR)/$(PROG).c ]; then \
	  echo "[prog] C source -> crt0 + linker script"; \
	  $(RISCV) $(ARCH) -T $(SW_DIR)/link.ld -nostdlib -nostartfiles -O1 \
	    -o $(SW_DIR)/$(PROG).elf $(SW_DIR)/crt0.s $(SW_DIR)/$(PROG).c; \
	elif [ -f $(SW_DIR)/$(PROG).s ]; then \
	  $(RISCV) $(ARCH) $(LDFLAGS) -o $(SW_DIR)/$(PROG).elf $(SW_DIR)/$(PROG).s; \
	else \
	  echo "no such file: $(SW_DIR)/$(PROG).{c,s}"; exit 1; \
	fi
	$(OBJCOPY) -O binary $(SW_DIR)/$(PROG).elf $(SW_DIR)/$(PROG).bin
	python3 -c "d=open('$(SW_DIR)/$(PROG).bin','rb').read(); d+=b'\x00'*((-len(d))%4); open('$(ROM)','w').write('\n'.join(f'{int.from_bytes(d[i:i+4],\"little\"):08x}' for i in range(0,len(d),4))+'\n')"
	@$(MAKE) --no-print-directory $(PROG_TARGET) PLUSARGS="$(PLUSARGS)"
# ---- everything, headless: unit tbs + riscv-tests + Spike diff -------------
.PHONY: check
check:
	@tools/check.sh
# ---- retirement-trace diff against Spike (harness, Claude-authored) --------
#   make cosim PROG="c_bubblesort m_ext_ctest"     (names or paths to .elf)
.PHONY: cosim
cosim:
ifndef PROG
	$(error PROG not set. Usage: make cosim PROG="<name> [<name> ...]")
endif
	@tools/cosim/run_cosim.sh $(PROG)
# ---- interactive VPI console -----------------------------------------------
.PHONY: uart-console
uart-console:
	@$(MAKE) --no-print-directory -C rtl/uart -f uart.mk console
# ---- sim/ delegation (Verilator co-sim harness, work in progress) ----------
sim:
	@$(MAKE) --no-print-directory -C sim -f sim.mk all
sim-clean:
	@$(MAKE) --no-print-directory -C sim -f sim.mk clean
# ---- interactive proc console: assemble PROG, run on proc with live stdin ---
#   make proc-console PROG=<name>
# Reuses the `prog` pipeline verbatim, overriding PROG_TARGET so the final
# dispatch runs proc.mk's `console` (no piped stdin) instead of the headless
# `test`. rtl-proc-console is the small delegating target it lands on.
.PHONY: rtl-proc-console
rtl-proc-console:
	@$(MAKE) --no-print-directory -C sim -f sim.mk console PLUSARGS="$(PLUSARGS)"
proc-console:
ifndef PROG
	$(error PROG not set. Usage: make proc-console PROG=<name> PLUSARGS=\"+cycles=2000\")
endif
	@$(MAKE) --no-print-directory prog PROG=$(PROG) PROG_TARGET=rtl-proc-console
.PHONY: rtl-proc-screen
rtl-proc-screen:
	@$(MAKE) --no-print-directory -C sim -f sim.mk screen PLUSARGS="$(PLUSARGS)"
proc-screen:
ifndef PROG
	$(error PROG not set. Usage: make proc-screen PROG=<name> PLUSARGS=\"+cycles=2000\")
else
	@$(MAKE) --no-print-directory prog PROG=$(PROG) PROG_TARGET=rtl-proc-screen
endif
.PHONY: rtl-proc-screen_only
rtl-proc-screen_only:
	@$(MAKE) --no-print-directory -C sim -f sim.mk screen_only PLUSARGS="$(PLUSARGS)"
proc-screen_only:
ifndef PROG
	$(error PROG not set. Usage: make proc-screen_only PROG=<name> PLUSARGS=\"+cycles=2000\")
else
	@$(MAKE) --no-print-directory prog PROG=$(PROG) PROG_TARGET=rtl-proc-screen_only
endif
