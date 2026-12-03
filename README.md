# RV32IM processor (with a GPU on the way)

A 5-stage pipelined RISC-V CPU written from scratch in Verilog, running on a
**Tang Nano 20K** FPGA and in simulation with Icarus Verilog. The long-term goal
is a CPU plus a GPU core on one chip, fast enough to run casual games. The CPU
works; the GPU is the next build.

**New here?** [GETTING_STARTED.md](GETTING_STARTED.md) takes you from a clean
Mac to running programs on the core in a few minutes.

## Status

| | |
|---|---|
| ISA | **RV32IM** (base integer + multiply/divide), machine mode only, no CSRs or traps yet |
| Pipeline | IF · ID · EX · MEM · WB, full forwarding, load-use stall |
| Branches | 64-entry BTB + 2-bit counters at fetch, resolved in EX, 2-cycle mispredict penalty |
| Multiply | single cycle, one DSP block (33x33 signed product) |
| Divide | iterative, 36 cycles, stalls the pipeline |
| Memory | 32 KB unified block RAM (code, data, stack); instructions fetch from the low 8 KB |
| I/O | memory-mapped UART (115200 baud), 160x120 frame buffer |
| Verified | official `riscv-tests` rv32um, retirement-trace match against Spike, unit testbenches |
| Hardware | Tang Nano 20K (Gowin GW2AR-18) at 27 MHz: ~3150 LUT, ~1130 registers, 1 DSP, 36/46 BSRAM |

The roadmap, in order: machine-mode traps and interrupts (Zicsr) → GPU command
buffer and line rasterizer → HDMI video → 3D transform and triangle rasterization
on the GPU → SDRAM main memory with caches.

## Architecture

```
            ┌────────── branch predictor (BTB + BHT) ──────────┐
            ▼                                                  │ update / mispredict
  ┌────┐   ┌────┐   ┌──────────────────────┐   ┌─────┐   ┌────┐
  │ IF │──▶│ ID │──▶│ EX                    │──▶│ MEM │──▶│ WB │
  └────┘   └────┘   │ ALU, branch unit,     │   └─────┘   └────┘
    │        │      │ 1-cycle mul, iter div │      │         │
    │        │      └──────────────────────┘      │         │
    │        └── hazard unit (load-use stall) ◀── forwarding ┘
    │                                             │
    ▼  instruction port              data port    ▼
  ┌────────────────────────────────────────────────────────┐
  │ unified memory: 32 KB RAM + instruction mirror          │──  VRAM 160x120
  └────────────────────────────────────────────────────────┘──  UART
```

### Memory map

| Address | Device |
|---|---|
| `0x0000_0000` – `0x0000_7FFF` | RAM, 32 KB. Code is linked at 0; only the low 8 KB is fetchable. Stack starts at the top. |
| `0xFFFD_FFFC` | simulation exit: writing `0xC0DEDEAD` ends a `+halt_watch` run |
| `0xFFFE_0000` – `0xFFFE_FFFF` | VRAM, 160x120, one palette-index byte per pixel |
| `0xFFFF_0000` | UART TX (write) |
| `0xFFFF_0004` | UART RX (read) |
| `0xFFFF_0008` | UART STATUS: bit 0 RX empty, 1 RX full, 2 TX empty, 3 TX full |
| `0xFFFF_000C` | UART CTL: interrupt enables, error acknowledge, baud divisor |

Anything else reads 0 and ignores writes.

## Verification

```
make check
```

runs everything headless in about 35 seconds:

- **Unit testbenches** for each module under `rtl/`.
- **riscv-tests rv32um**: the official RISC-V compliance tests for multiply and
  divide, on the full core.
- **Spike trace diff**: each program runs on the RTL and on
  [Spike](https://github.com/riscv-software-src/riscv-isa-sim), the reference
  RISC-V simulator. Every retired instruction's PC and register write is
  compared, and the first mismatch is reported with disassembly. 21 programs
  currently match instruction for instruction.

## Repository layout

| Path | Contents |
|---|---|
| `rtl/<module>/` | one directory per module: `src/`, `tb/` (testbench), `<module>.mk` |
| `rtl/proc/` | the top level: pipeline registers and wiring |
| `software/` | test programs and demos (C and assembly), `crt0.s`, `link.ld` |
| `software/riscv_tests_env/` | bare-metal environment for the upstream riscv-tests |
| `sim/` | interactive harness: live keyboard and an SDL window showing VRAM |
| `tools/cosim/` | Spike-based reference model and trace diff |
| `tools/check.sh` | `make check` |
| `third_party/riscv-tests/` | upstream tests, with their own license |
| `docs/BUILD.md` | build system reference: every target, plusarg and known issue |

## Programs worth trying

| Program | What it does |
|---|---|
| `c_bubblesort` | sorts an array, prints before and after |
| `pong` | Pong in the SDL window, keyboard controlled (`make proc-screen_only PROG=pong`) |
| `bench_muldiv` | multiply/divide benchmark; build it as rv32i and rv32im to compare (40k vs 446k cycles) |
| `core_selfcheck` | self-checking test of the base instruction set |
| `m_ext_test` | self-checking test of every M instruction |

## License

No license has been chosen yet, so all rights are reserved by default. The code
in `third_party/riscv-tests/` is under its own license.
