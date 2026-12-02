#!/bin/bash
# run_riscv_tests.sh -- build and simulate the riscv-tests rv32um suite on proc.
#
# Sources: third_party/riscv-tests (official, unmodified). Environment:
# software/riscv_tests_env/riscv_test.h (bare-metal, UART PASS/FAIL report).
#
# Usage (from anywhere):   software/run_riscv_tests.sh [test ...]
# Default: all eight rv32um tests. Exit status is nonzero if any test fails.
# Also writes build/riscv-tests/<test>.hex, usable as a ROM for the board.
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
SW=$ROOT/software
ISA=$ROOT/third_party/riscv-tests/isa
OUT=$ROOT/build/riscv-tests
PROC=$ROOT/rtl/proc
mkdir -p "$OUT"

TESTS=${*:-"mul mulh mulhsu mulhu div divu rem remu"}
DEPS=$(sed -n '/^DEPS/,/)$/p' "$PROC/proc.mk" | grep -o '\.\./[^ )\\]*' | tr '\n' ' ')
fails=0

for t in $TESTS; do
  elf=$OUT/$t.elf; hex=$OUT/$t.hex
  if ! riscv64-elf-gcc -march=rv32im -mabi=ilp32 -nostdlib -nostartfiles \
        -T "$SW/link.ld" -I "$SW/riscv_tests_env" -I "$ISA/macros/scalar" -I "$SW" \
        -Wa,-I"$SW" -DTEST_NAME="\"$t\"" "$ISA/rv32um/$t.S" -o "$elf" 2>"$OUT/$t.build.log"; then
    echo "$t: BUILD FAILED"; sed -n 1,5p "$OUT/$t.build.log"; fails=$((fails+1)); continue
  fi
  riscv64-elf-objcopy -O binary "$elf" "$OUT/$t.bin"
  python3 -c "
import struct,sys
d=open(sys.argv[1],'rb').read(); d+=b'\0'*(-len(d)%4)
print('\n'.join('%08x'%w for w in struct.unpack('<%dI'%(len(d)//4),d)))" "$OUT/$t.bin" > "$hex"
  ( cd "$PROC" && iverilog -g2012 -DUMEM_HEXFILE=\"$hex\" -I../instruction_mem/src -I../uart/src \
      -o "$OUT/$t.vvp" src/proc.v $DEPS tb/proc_tb.v ) > "$OUT/$t.sim.log" 2>&1 \
    || { echo "$t: SIM COMPILE FAILED"; fails=$((fails+1)); continue; }
  res=$( cd "$PROC" && printf '' | vvp -M build -m uart_vpi "$OUT/$t.vvp" +halt_watch +noregs +cycles=20000 2>&1 \
         | grep -E "^$t (PASS|FAIL)" )
  echo "${res:-$t: NO RESULT (timeout or crash)}"
  case "$res" in *PASS) ;; *) fails=$((fails+1)) ;; esac
done

echo "rv32um: $fails failing"
exit $fails
