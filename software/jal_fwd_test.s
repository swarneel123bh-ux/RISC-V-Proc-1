# jal_fwd_test.s -- regression: forwarding the LINK value of JAL/JALR.
#
# Bug: EX/MEM forwarding used the jump's ALU result (the target address)
# instead of pc+4. Hit when the first instruction at a jump target reads the
# link register, and only once the predictor sends the target straight after
# the jump (no flush bubble), so each case runs in a loop to train it.
# libgcc's __umodsi3 starts with `mv t0, ra` and hung on rv32i builds.
#
# Build:
#   riscv64-elf-gcc -march=rv32i -mabi=ilp32 -nostdlib -T link.ld jal_fwd_test.s -o jal_fwd_test.elf
#   riscv64-elf-objcopy -O binary jal_fwd_test.elf jal_fwd_test.bin
# Run with +halt_watch. x29 = 0x600D600D pass, 0xBAD0BAD0 fail (x31 = check id,
# x28 = got, x30 = expected).

.macro CHK id, reg, lbl          # expected value = address of label
  li   x31, \id
  la   x30, \lbl
  mv   x28, \reg
  bne  \reg, x30, fail
.endm

.include "asm_report.inc"

.section .text.init
.globl _start
_start:
  li   x29, 0
  li   s0, 6                     # loop count (trains the predictor)

loop:
  # case 1: callee reads ra as its very first instruction (EX/MEM forward)
  jal  ra, f_first
ret1:
  CHK  1, t0, ret1
  # case 2: callee reads ra in its second instruction (MEM/WB forward)
  jal  ra, f_second
ret2:
  CHK  2, t1, ret2
  # case 3: jalr link used right away at the target
  la   t2, f_jalr
  jalr a5, 0(t2)
ret3:
  CHK  3, t3, ret3
  # case 4: link register used as rs2 (forward B path)
  jal  a6, f_rs2
ret4:
  CHK  4, t4, ret4
  addi s0, s0, -1
  bnez s0, loop

  li   x29, 0x600D600D
  j    done

f_first:
  mv   t0, ra                    # needs pc+4 of the jal, forwarded from EX/MEM
  ret
f_second:
  nop
  mv   t1, ra                    # MEM/WB forward
  ret
f_jalr:
  mv   t3, a5
  jr   a5
f_rs2:
  add  t4, x0, a6                # link as rs2
  jr   a6

fail:
  li   x29, 0xBAD0BAD0
done:
  REPORT "JAL-FWD"                  # UART PASS/FAIL line + halt sentinel
halt:
  j    halt

