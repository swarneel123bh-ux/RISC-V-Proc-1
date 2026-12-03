// spike_proc.cc -- Claude-authored harness, NOT Swarneel's RTL.
//
// Reference model for retirement-trace diffing. Drives Spike's processor_t
// (the official RISC-V ISA model, libriscv) with proc's memory map instead of
// Spike's own SoC, because Spike's SoC puts its debug module at 0x0-0x1000,
// on top of proc's RAM, and has no flag to move it.
//
// Memory map (matches data_mem.v):
//   [0x00000000, 0x00008000)  RAM, loaded from the same program.hex as the RTL
//   everything else           device space: loads are REPLAYED from the RTL
//                             trace (see below), stores are dropped, except
//                             0xFFFF0000 (UART TX)  byte printed to stderr
//                             0xFFFDFFFC <- 0xC0DEDEAD  exit sentinel: stop
//
// Replay: device reads (UART STATUS/RX, VRAM, unmapped) depend on timing the
// ISA model does not have. The RTL trace records every device load's value;
// feeding those back makes a STATUS polling loop spin the same number of times
// on both sides. Without --replay, STATUS reads 0x5 (TX empty, RX empty) and
// every other device load reads 0.
//
// Trace format, one line per retired instruction, identical to proc_tb's:
//   PPPPPPPP                      no register written
//   PPPPPPPP xN VVVVVVVV          rd != 0 written with V
//   PPPPPPPP xN VVVVVVVV @AAAAAAAA  device load (logged even when rd == 0)
//
// Usage: spike_proc [--isa=rv32im] [--replay=<rtl trace>] [--max=<n>]
//                   [--allow-traps] <program.hex>   (trace on stdout)

#include "processor.h"
#include "simif.h"
#include "cfg.h"
#include "mmu.h"

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <fstream>
#include <iostream>
#include <map>
#include <sstream>
#include <string>

static const reg_t RAM_BYTES = 0x8000;
static const reg_t UART_TX = 0xFFFF0000;
static const reg_t UART_STATUS = 0xFFFF0008;
static const reg_t EXIT_ADDR = 0xFFFDFFFC;
static const uint32_t EXIT_MAGIC = 0xC0DEDEAD;

struct replay_t {
  uint32_t pc, addr, value;
};

class proc_sim_t : public simif_t {
 public:
  proc_sim_t(cfg_t* cfg) : cfg_(cfg) { memset(ram_, 0, sizeof ram_); }

  char* addr_to_mem(reg_t paddr) override {
    return paddr < RAM_BYTES ? ram_ + paddr : nullptr;
  }
  bool mmio_fetch(reg_t, size_t, uint8_t*) override { return false; }

  bool mmio_load(reg_t paddr, size_t len, uint8_t* bytes) override {
    uint32_t v = 0;
    if (use_replay) {
      if (replay.empty()) {
        fprintf(stderr, "spike_proc: device load @%08llx but the replay queue is empty\n",
                (unsigned long long)paddr);
        replay_error = true;
      } else {
        replay_t r = replay.front();
        replay.pop_front();
        if (r.addr != (uint32_t)paddr) {
          fprintf(stderr,
                  "spike_proc: device load @%08llx, but the RTL's next device load "
                  "was @%08x (pc %08x)\n",
                  (unsigned long long)paddr, r.addr, r.pc);
          replay_error = true;
        }
        v = r.value;
      }
    } else if (paddr == UART_STATUS) {
      v = 0x5;
    }
    memcpy(bytes, &v, len);  // low `len` bytes: the raw bytes of a subword load
    last_dev_load = true;
    last_dev_addr = (uint32_t)paddr;
    last_dev_value = v;
    return true;
  }

  bool mmio_store(reg_t paddr, size_t len, const uint8_t* bytes) override {
    uint32_t v = 0;
    memcpy(&v, bytes, len < 4 ? len : 4);
    if (paddr == UART_TX) fputc((int)(v & 0xFF), stderr);
    if (paddr == EXIT_ADDR && len == 4 && v == EXIT_MAGIC) exited = true;
    return true;  // unmapped stores are dropped, as in data_mem.v
  }

  void proc_reset(unsigned) override {}
  const cfg_t& get_cfg() const override { return *cfg_; }
  const std::map<size_t, processor_t*>& get_harts() const override { return harts; }
  const char* get_symbol(uint64_t) override { return nullptr; }

  char ram_[RAM_BYTES];
  std::map<size_t, processor_t*> harts;
  std::deque<replay_t> replay;
  bool use_replay = false;
  bool replay_error = false;
  bool exited = false;
  bool last_dev_load = false;
  uint32_t last_dev_addr = 0, last_dev_value = 0;

 private:
  cfg_t* cfg_;
};

static bool writes_rd(uint32_t insn) {
  switch (insn & 0x7F) {
    case 0x37: case 0x17: case 0x6F: case 0x67:  // LUI AUIPC JAL JALR
    case 0x03: case 0x13: case 0x33:             // LOAD OP-IMM OP
      return true;
    case 0x73:                                   // SYSTEM: CSR ops only
      return ((insn >> 12) & 7) != 0;
    default:
      return false;
  }
}

static void load_hex(proc_sim_t& sim, const char* path) {
  std::ifstream f(path);
  if (!f) { fprintf(stderr, "spike_proc: cannot open %s\n", path); exit(2); }
  std::string line;
  reg_t addr = 0;
  while (std::getline(f, line)) {
    if (line.empty()) continue;
    if (addr + 4 > RAM_BYTES) { fprintf(stderr, "spike_proc: %s larger than RAM\n", path); exit(2); }
    uint32_t w = (uint32_t)strtoul(line.c_str(), nullptr, 16);
    memcpy(sim.ram_ + addr, &w, 4);
    addr += 4;
  }
}

// Device loads in the RTL trace: lines with an @ADDR field.
static void load_replay(proc_sim_t& sim, const char* path) {
  std::ifstream f(path);
  if (!f) { fprintf(stderr, "spike_proc: cannot open %s\n", path); exit(2); }
  std::string line;
  while (std::getline(f, line)) {
    size_t at = line.find('@');
    if (at == std::string::npos) continue;
    std::istringstream ss(line);
    std::string pc, rd, val;
    ss >> pc >> rd >> val;
    sim.replay.push_back({(uint32_t)strtoul(pc.c_str(), nullptr, 16),
                          (uint32_t)strtoul(line.c_str() + at + 1, nullptr, 16),
                          (uint32_t)strtoul(val.c_str(), nullptr, 16)});
  }
  sim.use_replay = true;
}

int main(int argc, char** argv) {
  const char* isa = "rv32im";
  const char* hex = nullptr;
  const char* replay = nullptr;
  unsigned long long max_insns = 10000000ULL;
  bool allow_traps = false;

  for (int i = 1; i < argc; i++) {
    if (!strncmp(argv[i], "--isa=", 6)) isa = argv[i] + 6;
    else if (!strncmp(argv[i], "--replay=", 9)) replay = argv[i] + 9;
    else if (!strncmp(argv[i], "--max=", 6)) max_insns = strtoull(argv[i] + 6, nullptr, 0);
    else if (!strcmp(argv[i], "--allow-traps")) allow_traps = true;
    else if (argv[i][0] == '-') { fprintf(stderr, "spike_proc: unknown option %s\n", argv[i]); return 2; }
    else hex = argv[i];
  }
  if (!hex) {
    fprintf(stderr, "usage: spike_proc [--isa=rv32im] [--replay=<rtl trace>] [--max=<n>] "
                    "[--allow-traps] <program.hex>\n");
    return 2;
  }

  cfg_t cfg;
  cfg.isa = isa;
  cfg.priv = "m";
  cfg.hartids = {0};
  cfg.pmpregions = 0;  // no PMP: every M-mode access allowed

  proc_sim_t sim(&cfg);
  load_hex(sim, hex);
  if (replay) load_replay(sim, replay);

  processor_t proc(isa, "m", &cfg, &sim, 0, false, nullptr, std::cerr);
  sim.harts[0] = &proc;
  proc.reset();
  state_t* st = proc.get_state();
  st->pc = 0;  // proc resets to 0; Spike's default reset vector is its boot ROM

  unsigned long long n = 0;
  int rc = 0;
  while (!sim.exited) {
    if (n >= max_insns) { fprintf(stderr, "spike_proc: stopped at --max=%llu\n", max_insns); rc = 3; break; }
    uint32_t pc = (uint32_t)st->pc;
    uint32_t insn = 0;
    if (pc + 4 <= RAM_BYTES) memcpy(&insn, sim.ram_ + pc, 4);
    reg_t retired = st->minstret->read();
    sim.last_dev_load = false;

    proc.step(1);

    // proc fetches from the memory it stores to, so self-modifying code needs
    // no FENCE.I there (smc_busy_test, self_modify rely on it). Spike caches
    // decoded instructions until FENCE.I, which the spec allows; drop that
    // cache after every store so Spike fetches what proc fetches.
    if ((insn & 0x7F) == 0x23) proc.get_mmu()->flush_icache();

    if (st->minstret->read() == retired) {  // trapped: nothing retired
      if (!allow_traps) {
        if (insn == 0) {  // proc has no illegal-instruction trap yet (Phase 2.5)
          fprintf(stderr, "spike_proc: fell off the program: pc %08x holds 0x00000000 "
                          "after %llu instructions\n", pc, n);
          rc = 6;
          break;
        }
        fprintf(stderr, "spike_proc: trap at pc %08x (insn %08x), mcause %llx\n", pc, insn,
                (unsigned long long)st->mcause->read());
        rc = 4;
        break;
      }
      continue;
    }
    n++;

    unsigned rd = (insn >> 7) & 0x1F;
    // A device load prints Spike's own rd value (its sign/zero extension of the
    // replayed bytes), so a subword-extension bug in the RTL still shows up.
    if (sim.last_dev_load)
      printf("%08x x%u %08x @%08x\n", pc, rd,
             rd ? (uint32_t)st->XPR[rd] : sim.last_dev_value, sim.last_dev_addr);
    else if (writes_rd(insn) && rd != 0)
      printf("%08x x%u %08x\n", pc, rd, (uint32_t)st->XPR[rd]);
    else
      printf("%08x\n", pc);

    if (sim.replay_error) { rc = 5; break; }
  }
  fflush(stdout);
  if (sim.exited) fprintf(stderr, "\nspike_proc: exit sentinel after %llu instructions\n", n);
  return rc;
}
