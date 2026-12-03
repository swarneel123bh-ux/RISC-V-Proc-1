# tools/cosim/Makefile -- Claude-authored harness, NOT Swarneel's RTL.
# Builds spike_proc against Homebrew's riscv-isa-sim (Spike) library.
SPIKE  ?= $(shell brew --prefix riscv-isa-sim)
CXX    ?= c++
CXXFLAGS := -std=c++20 -O2 -I$(SPIKE)/include -I$(SPIKE)/include/riscv -I$(SPIKE)/include/fesvr
LDLIBS   := -L$(SPIKE)/lib -Wl,-rpath,$(SPIKE)/lib -lriscv -lsoftfloat -ldisasm -lfesvr

build/spike_proc: spike_proc.cc
	@mkdir -p build
	$(CXX) $(CXXFLAGS) -o $@ $< $(LDLIBS)

clean:
	rm -rf build
.PHONY: clean
