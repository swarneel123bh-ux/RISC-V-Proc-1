# smc_busy_test.s -- regression: mispredict while a multi-cycle op is busy.
#
# A taken branch at X trains the BTB/BHT (predict taken). The program then
# overwrites X with `divu a2, a0, a1` (self-modifying code). The next fetch of X still
# hits the BTB and is predicted taken, so the divide reaches EX carrying a
# false "taken" prediction. Before the fix, the mispredict flush fired while
# the divider was busy: ID/EX was zeroed (the divide was lost) and the held PC
# dropped the redirect. After the fix the redirect waits for the divide's last
# cycle.
#
# Build (rv32im):
#   riscv64-elf-gcc -march=rv32im -mabi=ilp32 -nostdlib -T link.ld smc_busy_test.s -o smc_busy_test.elf
#   riscv64-elf-objcopy -O binary smc_busy_test.elf smc_busy_test.bin
# Result over UART: "SMC-BUSY PASS" / "SMC-BUSY FAIL <check id>".
# Registers too: x29 = 0x600D600D pass, 0xBAD0BAD0 fail (x31 id, x28 got, x30 expected).

.include "asm_report.inc"

.macro CHK id, reg, exp
  li   x31, \id
  li   x30, \exp
  mv   x28, \reg
  bne  \reg, x30, fail
.endm

.section .text.init
.globl _start
_start:
  li   x29, 0
  li   a0, 100                    # divide operands (a0-a2: t0-t3 are scratch)
  li   a1, 7
  li   s0, 0                      # iteration
  li   s1, 0                      # executions of the instruction after X
  li   s2, 0                      # how many times X produced 14

loop:
  li   a2, 0
X:
  beq  x0, x0, after_x            # taken; rewritten to `divu a2, a0, a1`
after_x:
  addi s1, s1, 1
  li   t0, 14
  bne  a2, t0, 3f
  addi s2, s2, 1
3:
  addi s0, s0, 1
  li   t0, 4                      # after 4 taken executions: patch X
  bne  s0, t0, 2f
  la   t1, X
  la   t2, divword
  lw   t3, 0(t2)
  sw   t3, 0(t1)
2:
  li   t0, 7
  blt  s0, t0, loop               # 7 iterations: X is a branch 4x, a divide 3x

  CHK  1, s1, 7                   # instruction after X ran once per iteration
  CHK  2, s2, 3                   # the divide produced 14 in all three iterations
  CHK  3, a2, 14
  li   x29, 0x600D600D
  j    done

fail:
  li   x29, 0xBAD0BAD0
done:
  REPORT "SMC-BUSY"
halt:
  j    halt

.pushsection .rodata
.balign 4
divword:
  divu a2, a0, a1                 # instruction word copied over X
.popsection
