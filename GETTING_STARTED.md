# Getting started

From a clean Mac to running programs on the core. Everything here is
simulation; the FPGA flow is not in the repo yet.

The project is developed on **macOS with Homebrew**. Linux should work with the
same tools from your package manager, but is untested.

## 1. Install the tools

Command Line Tools (C compiler for the simulator plug-ins, plus `make` and `python3`):

```bash
xcode-select --install
```

Simulator, RISC-V cross-compiler and SDL:

```bash
brew install icarus-verilog riscv64-elf-gcc sdl2
```

Spike, the reference RISC-V simulator used by `make check` and `make cosim`.
It comes from the RISC-V project's own Homebrew tap, which Homebrew makes you
trust explicitly:

```bash
brew tap riscv-software-src/riscv
```

```bash
brew trust --formula riscv-software-src/riscv/riscv-isa-sim
```

```bash
brew install riscv-isa-sim
```

Optional, for viewing waveforms:

```bash
brew install surfer
```

## 2. Get the code

```bash
git clone https://github.com/swarneel123bh-ux/RISC-V-Proc-1.git
```

```bash
cd RISC-V-Proc-1
```

## 3. Check that everything works

```bash
make check
```

About 35 seconds. It runs every unit testbench, the official riscv-tests
multiply/divide suite, and a trace comparison against Spike, then prints
`ALL CHECKS PASSED`. A few testbenches are listed as "not self-checking"; that
is expected. If something fails, the logs are in `build/check/`.

## 4. Run a program

```bash
make prog PROG=c_bubblesort PROG_TARGET=rtl-proc-run PLUSARGS="+halt_watch"
```

This compiles `software/c_bubblesort.c`, loads it into the simulated core's
memory, and runs it. The program's UART output appears in your terminal:

```
Before: 1  4  2  6  8  3  5  7  9  10
After: 1  2  3  4  5  6  7  8  9  10

***PROGRAM EXITED ***
HALT cycle=3743 ***
cycles=3740 branches=857 mispredicts=218 percentage_mispredicts=25%
x0 = 00000000
...
```

What the options mean:

- `PROG=c_bubblesort`: a file in `software/`, without the `.c` or `.s`.
- `PROG_TARGET=rtl-proc-run`: run headless. Leave it out to also open the
  waveform in Surfer after the run.
- `PLUSARGS="+halt_watch"`: stop when the program calls `exit_()`. Without it,
  the simulation runs until you press **ESC**.

Try the others the same way: `m_ext_test`, `core_selfcheck`, `bench_muldiv`.

The linker warns that the ELF "has a LOAD segment with RWX permissions" on
every build. That is expected: code and data share one memory image, and
nothing enforces permissions on it.

## 5. Play Pong

```bash
make proc-screen_only PROG=pong
```

An SDL window shows the frame buffer and takes the keyboard: **w / s** move the
left paddle, **↑ / ↓** the right, **q** stops the game, **ESC** closes the
simulation. It is a cycle-level simulation of the whole CPU, so expect a few
frames per second.

## 6. Compare against Spike

```bash
make cosim PROG="c_bubblesort m_ext_ctest"
```

Each program runs on the RTL and on Spike, and every retired instruction is
compared. A match prints `MATCH: N retired instructions identical`. A mismatch
prints the first instruction where they disagree, with the instructions before
it, which is usually enough to find a pipeline bug without opening a waveform.

## 7. Write your own program

C programs need no boilerplate beyond `main`. `software/crt0.s` sets up the
stack and clears `.bss`, and `software/link.ld` places everything at address 0.

```c
// software/hello.c
#define UART_TX     (*(volatile unsigned int *)0xFFFF0000)
#define UART_STATUS (*(volatile unsigned int *)0xFFFF0008)
#define EXIT        (*(volatile unsigned int *)0xFFFDFFFC)

static void putc_(char c) {
  while (UART_STATUS & 0x8) { }          // TX buffer full: wait
  UART_TX = c;
}

int main(void) {
  for (const char *s = "hello, RV32IM\n"; *s; s++) putc_(*s);
  while (!(UART_STATUS & 0x4)) { }       // let the last byte leave
  EXIT = 0xC0DEDEAD;                     // ends a +halt_watch run
  return 0;
}
```

```bash
make prog PROG=hello PROG_TARGET=rtl-proc-run PLUSARGS="+halt_watch +noregs"
```

Things to know:

- **No C library.** Builds use `-nostdlib`: no `printf`, `malloc` or `memcpy`
  unless you write them. Multiply and divide are hardware instructions.
- **Code must fit in 8 KB.** The whole image (code, data, stack) is 32 KB, but
  only the low 8 KB can hold instructions. The link fails if code is bigger.
- **Assembly (`.s`) programs get no startup code**: no `crt0.s`, no stack
  pointer, linked at 0x0 with `-Ttext=0x0`.
- The memory map is in the [README](README.md#memory-map).

## 8. Where to go next

- [docs/BUILD.md](docs/BUILD.md): every make target, plusarg, and known issue.
- `rtl/proc/src/proc.v`: the pipeline, the place to start reading the RTL.
- `make rtl-<module>-run`: run one module's testbench and open its waveform,
  e.g. `make rtl-alu-run`.
