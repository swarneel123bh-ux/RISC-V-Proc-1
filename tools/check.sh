#!/bin/bash
# check.sh -- Claude-authored harness, NOT Swarneel's RTL.
#
# Every automated check in the repo, headless, one summary. `make check`.
#   1. unit testbenches   rtl/<m>/<m>.mk test, judged by their PASS/FAIL lines
#   2. riscv-tests        official rv32um suite on the full core
#   3. Spike trace diff   retirement trace of the core vs Spike, per program
# Exit status is nonzero if anything failed. Logs in build/check/.
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
LOG=$ROOT/build/check
mkdir -p "$LOG"
cd "$ROOT"

# Not run as unit tests:
#   proc  -- the whole core; covered by sections 2 and 3, and its own test
#            target is interactive (waits for ESC, opens Surfer)
#   uart  -- uart.mk expects tb/uart_top_tb.v, which is not in the repo
UNIT_SKIP="proc uart"

# Programs for the trace diff: everything with a defined end state.
COSIM_PROGS="c_bubblesort m_ext_ctest m_ext_test smc_busy_test jal_fwd_test bench_muldiv
             core_selfcheck self_modify bss_test jbtype_test subword_test loaduse_test u_i_r_type_test"

fail=0
red()   { printf '\033[31m%s\033[0m' "$1"; }
green() { printf '\033[32m%s\033[0m' "$1"; }

echo "== 1. unit testbenches"
nocheck=""
for mk in rtl/*/*.mk; do
  m=$(basename "$mk" .mk)
  case " $UNIT_SKIP " in *" $m "*) continue ;; esac
  out=$LOG/unit_$m.log
  make -s "rtl-$m-test" </dev/null >"$out" 2>&1
  rc=$?
  if [ $rc -ne 0 ] || grep -q -E 'FAIL([^=]|$)|FAIL=[1-9]|FAILED|[1-9][0-9]* failed|[1-9][0-9]* error' "$out"; then
    printf '  %-24s %s  (%s)\n' "$m" "$(red FAIL)" "$out"; fail=$((fail+1))
  elif grep -q -E 'PASS|passed' "$out"; then
    printf '  %-24s %s\n' "$m" "$(green pass)"
  else
    nocheck="$nocheck $m"
  fi
done
[ -n "$nocheck" ] && echo "  ran, but print no PASS/FAIL (not self-checking):$nocheck"
echo "  skipped: proc (covered below), uart (tb/uart_top_tb.v missing from the repo)"

echo "== 2. riscv-tests rv32um"
make -s -C rtl/proc -f proc.mk build/uart_vpi.vpi >/dev/null 2>&1
if software/run_riscv_tests.sh >"$LOG/riscv_tests.log" 2>&1; then
  echo "  $(green pass)  $(tail -1 "$LOG/riscv_tests.log")"
else
  echo "  $(red FAIL)"; grep -v PASS "$LOG/riscv_tests.log" | sed 's/^/    /'; fail=$((fail+1))
fi

echo "== 3. Spike trace diff"
# shellcheck disable=SC2086
CYCLES=${CYCLES:-300000} tools/cosim/run_cosim.sh $COSIM_PROGS build/riscv-tests/*.elf \
  >"$LOG/cosim.log" 2>&1
paste -d' ' <(grep '^== ' "$LOG/cosim.log" | sed 's/^== //') \
            <(grep -E '^(MATCH|DIVERGE)' "$LOG/cosim.log") |
while read -r name verdict rest; do
  if [ "$verdict" = "MATCH:" ]; then printf '  %-24s %s  %s\n' "$name" "$(green match)" "${rest%% retired*}"
  else printf '  %-24s %s\n' "$name" "$(red DIVERGE)"; fi
done
c_div=$(grep -c '^DIVERGE' "$LOG/cosim.log")
c_all=$(grep -c '^== ' "$LOG/cosim.log")
c_ok=$(grep -c '^MATCH' "$LOG/cosim.log")
if [ "$c_div" -ne 0 ] || [ "$c_ok" -ne "$c_all" ]; then
  echo "  details: $LOG/cosim.log"; fail=$((fail+1))
fi

echo
if [ $fail -eq 0 ]; then echo "$(green 'ALL CHECKS PASSED')"; else echo "$(red "$fail check group(s) failed")"; fi
exit $fail
