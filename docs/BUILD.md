# Build system reference

How the root `Makefile`, the per-module `rtl/<m>/<m>.mk` files, `sim/sim.mk`
and the scripts under `tools/` fit together. Everything runs from the **repo
root** unless stated otherwise. For a first run, read
[GETTING_STARTED.md](../GETTING_STARTED.md) instead.

---

## 0. The short answer

```
make check                       # every automated check, headless (~35 s)
make prog PROG=c_bubblesort      # build software/c_bubblesort.c, run it on the core
make cosim PROG=c_bubblesort     # same program, retirement trace diffed against Spike
make proc-screen PROG=pong       # interactive: SDL window + keyboard
```

`PROG` takes a bare name: no extension, no path. `software/<name>.c` is tried
first, then `software/<name>.s`; if both exist **the `.c` wins silently**.

`PROG` is only read by `prog`, `cosim`, `proc-console` and `proc-screen*`.
`make rtl-proc-test PROG=foo` accepts it, ignores it, and re-runs whatever
`software/rom/program.hex` was left by the last build.

---

## 1. Three ways to run the core

| | `rtl/proc/proc.mk` | `sim/sim.mk` | `tools/cosim/run_cosim.sh` |
|---|---|---|---|
| Entered by | `make prog`, `make rtl-proc*` | `make proc-console`, `make proc-screen*` | `make cosim`, `make check` |
| Top module | `proc_tb` (`rtl/proc/tb/`) | `sim_tb` (`sim/src/`) | `proc_tb` |
| Ends | ESC on the console, `+cycles=N`, or `+halt_watch` | ESC, or `+halt_watch` | `+halt_watch`, or a cycle cap |
| VPI loaded | `uart_vpi` | `uart_vpi` + `gpu_vpi` | `uart_vpi` |
| ROM | `software/rom/program.hex` | `software/rom/program.hex` | `build/cosim/<name>.hex` |
| Display | none | SDL window (`screen*`) | none |

All three compile the same RTL. The serial console in both testbenches is
`rtl/uart/tb/uart_host.v`: it talks to the core over its real `ser_rx` /
`ser_tx` pins and bridges to the terminal through `uart_vpi`.

---

## 2. Root Makefile targets

### Module discovery

```
RTL_MODULES := $(notdir $(patsubst %/,%,$(dir $(wildcard rtl/*/*.mk))))
```

A directory under `rtl/` is a module **if and only if** it contains a `.mk`,
and the `.mk` must be named after the directory (`rtl/foo/foo.mk`).
`rtl/create_module.py <name>` scaffolds one.

### Per-module targets

| Target | Runs in `<m>.mk` |
|---|---|
| `make rtl-<m>` | `all`: compile to `build/vvp/<m>_tb.vvp` |
| `make rtl-<m>-test` | `test`: run the testbench with `+dump` |
| `make rtl-<m>-run` | `run`: run, then open the waveform in Surfer |
| `make rtl-<m>-clean` | `clean`: `rm -rf build` |

**`proc` is the exception:** its `test` runs and then opens Surfer, and its
`run` is the headless one. Check the `.mk` before trusting the target name.

### Aggregate targets

- `make` / `make list`: print discovered modules and usage.
- `make check`: `tools/check.sh` (§5). Use this one.
- `make test`: every module's `test` in discovery order. Includes `proc`, which
  waits on the console and opens Surfer, so it is not headless.
- `make clean`: every module's `clean`, plus `sim-clean`.

### Program targets

| Target | Effect |
|---|---|
| `make prog PROG=<n>` | build → `program.hex` → `proc.mk`'s `test` (opens Surfer) |
| `make prog PROG=<n> PROG_TARGET=rtl-proc-run` | same, headless |
| `make proc-console PROG=<n>` | same build, then `sim.mk`'s `console` (live keyboard) |
| `make proc-screen PROG=<n>` | `sim.mk`'s `screen`: SDL window, keyboard in the terminal |
| `make proc-screen_only PROG=<n>` | `sim.mk`'s `screen_only`: the SDL window takes the keyboard |
| `make cosim PROG="<n> ..."` | `tools/cosim/run_cosim.sh` (§6) |
| `make sim` / `make sim-clean` | `sim.mk`'s `all` / `clean` |

The `proc-*` targets re-enter `prog` with `PROG_TARGET` overridden, so the
compile step is shared and only the final dispatch differs. Plusargs go through
`PLUSARGS`:

```
make prog PROG=c_bubblesort PROG_TARGET=rtl-proc-run PLUSARGS="+halt_watch +noregs"
```

---

## 3. What `make prog` does

```
1.  software/<PROG>.c exists?
      riscv64-elf-gcc $(ARCH) -T software/link.ld -nostdlib -nostartfiles -O1
        -o software/<PROG>.elf  software/crt0.s  software/<PROG>.c
    else software/<PROG>.s exists?
      riscv64-elf-gcc $(ARCH) -nostdlib -nostartfiles -Wl,-Ttext=0x0
        -o software/<PROG>.elf  software/<PROG>.s
    else: error

2.  riscv64-elf-objcopy -O binary  <PROG>.elf → <PROG>.bin
3.  pad to a multiple of 4, one little-endian 8-hex-digit word per line
      → software/rom/program.hex
4.  make $(PROG_TARGET)
```

`ARCH` defaults to `-march=rv32im -mabi=ilp32`. Builds use `-nostdlib`, so there
is no libgcc: under `rv32i`, any C `/` or `%` fails to link (`__udivsi3`). For
an rv32i baseline, pass `ARCH="-march=rv32i -mabi=ilp32"` and avoid them.

The `.elf`, `.bin` and `program.hex` are build outputs and are not in git.

### `.c` and `.s` builds differ

| | `.c` | `.s` |
|---|---|---|
| `crt0.s` linked | yes | **no** |
| `link.ld` used | yes | **no**, `-Ttext=0x0` only |
| `.bss` zeroed | yes | no |
| `sp` set | yes, from `__stack_top` | **no, set it yourself** |

This is also a diagnostic: an `.s` program whose register dump shows `x2`
holding a stack-like value is running a stale ROM from an earlier `.c` build.

### Memory limits

`link.ld` places everything in one 32 KB image at 0x0 with the stack at the
top. **Only the low 8 KB is fetchable**: the link fails with "text section
exceeds 8KB fetch ceiling" past it, and `proc_tb` prints `FATAL: PC ... above
fetch ceiling` if execution gets there anyway.

---

## 4. Inside `proc.mk` and `sim.mk`

```
proc.mk
  $(OUT): sources, deps, tb
      python3 software/imem_depth.py program.hex → rtl/instruction_mem/src/imem_params.vh
      iverilog -g2012 -Wall -I../instruction_mem/src -I../uart/src ...
  test:     printf 'X' | vvp -M build -m uart_vpi proc_tb.vvp +dump  ; surfer ...
  run:      vvp -M build -m uart_vpi proc_tb.vvp                     (headless)
  console:  identical to run
```

- `+dump` is only on `test`. After `run`, the VCD on disk is from an older run.
- `$(OUT)` does not depend on `program.hex`. That is fine: `$readmemh` reads the
  hex at every run, not at compile time.
- `DEPS` uses `$(wildcard ...)`. A path typo expands to nothing and shows up as
  an "unknown module" error at elaboration, not as a make error. **A new RTL
  file used by `proc` must be added to `DEPS` in `proc.mk` and to `SOURCES` in
  `sim/sim.mk`;** the second is easy to forget.
- `imem_params.vh` is generated but nothing includes it any more.

`sim.mk` adds `gpu_vpi` (VRAM → `/tmp/rv32_fb`) and the SDL viewer
`sim/build/sdl_screen` (`sdl2-config`). `screen` runs the viewer in the
background and keeps stdin for the core; `screen_only` pipes the viewer's
stdout into the simulator, so keys typed in the SDL window reach the core.

### Plusargs

| Plusarg | `proc_tb` | `sim_tb` | Effect |
|---|---|---|---|
| `+halt_watch` | yes | yes | stop when the program writes `0xC0DEDEAD` to `0xFFFDFFFC` (`exit_()`) |
| `+dump` | yes | yes | write the VCD |
| `+cycles=<n>` | yes | | stop after n cycles (0 = until ESC) |
| `+noregs` | yes | | skip the register dump at exit |
| `+mem=<hex> +n=<words>` | yes | | dump a memory window at exit |
| `+trace=<file>` | yes | | retirement trace for the Spike diff |

---

## 5. `make check`

`tools/check.sh` runs, headless:

1. **Unit testbenches**: every `rtl/<m>/<m>.mk` `test` target, judged by its
   PASS/FAIL lines. Testbenches that print neither are listed as "not
   self-checking". `proc` is skipped (it is covered by 2 and 3), and so is
   `uart`, whose `uart.mk` expects `tb/uart_top_tb.v`, which is not in the repo.
2. **riscv-tests rv32um** via `software/run_riscv_tests.sh` (upstream tests in
   `third_party/riscv-tests/`, environment in `software/riscv_tests_env/`).
3. **Spike trace diff** (§6) over 13 programs and the 8 rv32um tests.

Exit status is nonzero if any group failed; logs are in `build/check/`.

---

## 6. Spike trace diff

```
make cosim PROG="c_bubblesort m_ext_ctest"
tools/cosim/run_cosim.sh build/riscv-tests/mul.elf      # any ELF linked at 0x0
```

For each program: build → run `proc_tb +halt_watch +trace=...` → run
`tools/cosim/build/spike_proc` on the same hex → `trace_diff.py` prints `MATCH`
or the first retired instruction where the core and Spike disagree, with
disassembly and context.

- `spike_proc` links Homebrew's Spike library (`riscv-isa-sim`) and runs its
  CPU model on proc's memory map: RAM at 0, no Spike debug module or boot ROM.
- Loads outside RAM (UART, VRAM) take their values from the RTL trace, so a
  status-polling loop spins the same number of times on both sides.
- Spike's decoded-instruction cache is flushed after every store, matching the
  core, which runs self-modified code without `FENCE.I`.
- Compared per instruction: PC, destination register and value. Store
  addresses and data are not compared yet.
- A program with no exit is compared for as long as the RTL ran (`CYCLES=`,
  default 2,000,000). One that runs off its end into zeroed memory is compared
  up to that point, since the core has no illegal-instruction trap yet.

Outputs are in `build/cosim/<name>.{rtl,spike}.trace`.

---

## 7. Failure signatures

| Symptom | Cause |
|---|---|
| Register dump doesn't match the program you just wrote | `PROG` passed to a target that ignores it; ROM is stale. Use `make prog`. |
| `.s` program shows `x2` = stack-like value | Same: that value comes from `crt0`. |
| `undefined reference to '__udivsi3'` / `__umodsi3` | Built with `ARCH` set to rv32i; see §3. |
| `text section exceeds 8KB fetch ceiling` | Code over 8 KB; see §3. |
| `$readmemh: Not enough words in the file` | Benign: the program is smaller than the array. |
| `program.hex: No such file` on a fresh clone | Nothing built yet. Run `make prog PROG=<n>` once. |
| `dangling input port N (<name>) floating` | An instantiation is missing a port. |
| Unknown module at elaboration | `DEPS` / `SOURCES` missing a file (§4). |
| Surfer opens when you wanted headless | `proc`'s `test` opens it; use `PROG_TARGET=rtl-proc-run`. |
| Last few UART characters missing with `proc-console +halt_watch` | `sim_tb` stops at the exit write; `proc_tb` drains the UART first (§8). |

---

## 8. Known issues

- **`rtl/uart/tb/uart_top_tb.v` is missing.** `make rtl-uart-test` fails and
  `make check` skips the UART unit test. The UART is still exercised by every
  program that prints, on the full core.
- **`add4`, `gpu`, `mux2x1_32`, `program_counter`, `regfile` testbenches don't
  check their results**: they run and print nothing.
- **`sim_tb`'s `+halt_watch` stops without draining the UART**, cutting the tail
  of the output. `proc_tb` keeps simulating a few character times first.
- `proc.mk`'s `test`/`run` names are the reverse of every other module's.
- `proc.mk`'s `console` duplicates `run`.
- `imem_params.vh` and `software/imem_depth.py` are dead: nothing includes the
  header.
