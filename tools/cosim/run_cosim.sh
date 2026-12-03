#!/bin/bash
# run_cosim.sh -- Claude-authored harness, NOT Swarneel's RTL.
#
# Retirement-trace diff of proc against Spike. For each program:
#   1. build software/<name>.{c,s} (or take a given .elf) -> hex
#   2. run proc_tb with +halt_watch +trace          -> <name>.rtl.trace
#   3. run spike_proc on the same hex, replaying the RTL's device loads
#                                                   -> <name>.spike.trace
#   4. trace_diff.py names the first divergent instruction
#
# Usage:  tools/cosim/run_cosim.sh <name|path.elf> ...
#         CYCLES=<n> sets the RTL timeout (default 2000000).
# Outputs in build/cosim/. Exit status = number of programs that did not match.
set -u
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
SW=$ROOT/software
PROC=$ROOT/rtl/proc
COSIM=$ROOT/tools/cosim
OUT=$ROOT/build/cosim
CYCLES=${CYCLES:-2000000}
mkdir -p "$OUT"

[ $# -gt 0 ] || { echo "usage: $0 <name|path.elf> ..."; exit 2; }

make -s -C "$COSIM" build/spike_proc || exit 2
make -s -C "$PROC" -f proc.mk build/uart_vpi.vpi >/dev/null || exit 2
DEPS=$(sed -n '/^DEPS/,/)$/p' "$PROC/proc.mk" | grep -o '\.\./[^ )\\]*' | tr '\n' ' ')

fails=0
for arg in "$@"; do
  case "$arg" in
    *.elf) name=$(basename "$arg" .elf); elf=$(cd "$(dirname "$arg")" && pwd)/$(basename "$arg") ;;
    *)     name=$arg; elf=$OUT/$name.elf
           if [ -f "$SW/$name.c" ]; then
             riscv64-elf-gcc -march=rv32im -mabi=ilp32 -T "$SW/link.ld" -nostdlib -nostartfiles -O1 \
               -o "$elf" "$SW/crt0.s" "$SW/$name.c" || { echo "$name: BUILD FAILED"; fails=$((fails+1)); continue; }
           elif [ -f "$SW/$name.s" ]; then
             riscv64-elf-gcc -march=rv32im -mabi=ilp32 -nostdlib -nostartfiles -Wl,-Ttext=0x0 -I "$SW" \
               -o "$elf" "$SW/$name.s" || { echo "$name: BUILD FAILED"; fails=$((fails+1)); continue; }
           else
             echo "$name: no software/$name.{c,s}"; fails=$((fails+1)); continue
           fi ;;
  esac
  hex=$OUT/$name.hex
  riscv64-elf-objcopy -O binary "$elf" "$OUT/$name.bin"
  python3 -c "
import struct,sys
d=open(sys.argv[1],'rb').read(); d+=b'\0'*(-len(d)%4)
print('\n'.join('%08x'%w for w in struct.unpack('<%dI'%(len(d)//4),d)))" "$OUT/$name.bin" > "$hex"

  ( cd "$PROC" && iverilog -g2012 -DUMEM_HEXFILE=\"$hex\" -I../instruction_mem/src -I../uart/src \
      -o "$OUT/$name.vvp" src/proc.v $DEPS tb/proc_tb.v ) > "$OUT/$name.iverilog.log" 2>&1 \
    || { echo "$name: SIM COMPILE FAILED (see $OUT/$name.iverilog.log)"; fails=$((fails+1)); continue; }
  ( cd "$PROC" && printf '' | vvp -M build -m uart_vpi "$OUT/$name.vvp" \
      +halt_watch +noregs +cycles=$CYCLES +trace="$OUT/$name.rtl.trace" ) > "$OUT/$name.rtl.log" 2>&1
  # No exit sentinel (asm tests that end in a spin loop): compare only as many
  # instructions as the RTL retired before the timeout.
  max=""
  if ! grep -q 'PROGRAM EXITED' "$OUT/$name.rtl.log"; then
    max="--max=$(wc -l < "$OUT/$name.rtl.trace" | tr -d ' ')"
    echo "$name: note: no exit sentinel within $CYCLES cycles; comparing the first ${max#--max=} instructions"
  fi

  "$COSIM/build/spike_proc" --replay="$OUT/$name.rtl.trace" $max "$hex" \
      > "$OUT/$name.spike.trace" 2> "$OUT/$name.spike.log"
  src=$?
  echo "== $name"
  if [ $src -eq 6 ]; then
    # Program has no end loop and runs into zeroed memory. Spike stops there;
    # proc (no illegal-instruction trap yet) keeps going. Compare up to that point.
    n=$(wc -l < "$OUT/$name.spike.trace" | tr -d ' ')
    head -n "$n" "$OUT/$name.rtl.trace" > "$OUT/$name.rtl.prefix.trace"
    grep 'fell off' "$OUT/$name.spike.log" | sed 's/^spike_proc: /    note: /'
    python3 "$COSIM/trace_diff.py" "$OUT/$name.rtl.prefix.trace" "$OUT/$name.spike.trace" --elf "$elf" \
      || fails=$((fails+1))
    continue
  fi
  [ $src -eq 0 ] || { [ -n "$max" ] && [ $src -eq 3 ]; } \
    || { echo "    spike_proc stopped early (rc=$src):"; grep 'spike_proc:' "$OUT/$name.spike.log" | sed 's/^/    /'; }
  python3 "$COSIM/trace_diff.py" "$OUT/$name.rtl.trace" "$OUT/$name.spike.trace" --elf "$elf" \
    || fails=$((fails+1))
done
exit $fails
