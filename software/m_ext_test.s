# m_ext_test.s -- self-checking RV32M test (MUL*/DIV*/REM*) + pipeline hazards
#
# Build (rv32im):
#   riscv64-elf-gcc -march=rv32im -mabi=ilp32 -nostdlib -T link.ld m_ext_test.s -o m_ext_test.elf
#   riscv64-elf-objcopy -O binary m_ext_test.elf m_ext_test.bin
#   (then convert the .bin to rom/program.hex as usual)
# Run:
#   make -C rtl/proc -f proc.mk run PLUSARGS="+halt_watch +cycles=20000"
#
# Result (read from the register dump, or from the HALT line + regs):
#   x29 = 0x600D600D  -> every check passed
#   x29 = 0xBAD0BAD0  -> a check failed; x31 = failing check ID,
#                        x28 = value the DUT produced, x30 = expected value
#
# Registers x28..x31 are reserved for the checker; tests use x1..x27.
# Checks are grouped by ID: 1xx MUL, 2xx DIVU/REMU, 3xx signed DIV/REM,
# 4xx spec edge cases, 5xx pipeline hazards.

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

  # ============ 1xx: MUL / MULH / MULHSU / MULHU ============
  li   x1, 3
  li   x2, 7
  mul  x3, x1, x2
  CHK  101, x3, 21

  li   x1, -2
  li   x2, 3
  mul  x3, x1, x2
  CHK  102, x3, -6
  mulh x3, x1, x2
  CHK  103, x3, -1                # hi of -6 (signed)
  mulhu x3, x1, x2
  CHK  104, x3, 2                 # (2^32-2)*3 >> 32
  mulhsu x3, x1, x2
  CHK  105, x3, -1                # signed(-2) * unsigned(3)

  li   x1, 0x80000000
  li   x2, 0x80000000
  mulh x3, x1, x2
  CHK  106, x3, 0x40000000
  mulhu x3, x1, x2
  CHK  107, x3, 0x40000000

  li   x1, -1
  li   x2, 0x80000000
  mulhsu x3, x1, x2
  CHK  108, x3, -1                # -1 * 2^31 (unsigned) = -2^31 -> hi = -1
  mulhu x3, x1, x2
  CHK  109, x3, 0x7FFFFFFF

  li   x1, 0x00010000
  mul  x3, x1, x1
  CHK  110, x3, 0                 # 2^32 lo
  mulh x3, x1, x1
  CHK  111, x3, 1

  # ============ 2xx: DIVU / REMU ============
  li   x1, 100
  li   x2, 7
  divu x3, x1, x2
  CHK  201, x3, 14
  remu x3, x1, x2
  CHK  202, x3, 2

  li   x1, 21
  remu x3, x1, x2
  CHK  203, x3, 0                 # exact division

  li   x1, 5
  divu x3, x1, x2
  CHK  204, x3, 0                 # dividend < divisor
  remu x3, x1, x2
  CHK  205, x3, 5

  li   x1, -1                     # 0xFFFFFFFF
  li   x2, 10
  divu x3, x1, x2
  CHK  206, x3, 429496729
  remu x3, x1, x2
  CHK  207, x3, 5

  li   x1, -20                    # unsigned view of a negative
  li   x2, 3
  divu x3, x1, x2
  CHK  208, x3, 0x5555554E
  remu x3, x1, x2
  CHK  209, x3, 2

  # ============ 3xx: signed DIV / REM (truncate toward zero) ============
  li   x1, 20
  li   x2, 3
  div  x3, x1, x2
  CHK  301, x3, 6
  rem  x3, x1, x2
  CHK  302, x3, 2

  li   x1, -20
  div  x3, x1, x2
  CHK  303, x3, -6
  rem  x3, x1, x2
  CHK  304, x3, -2                # remainder takes dividend's sign

  li   x1, 20
  li   x2, -3
  div  x3, x1, x2
  CHK  305, x3, -6
  rem  x3, x1, x2
  CHK  306, x3, 2

  li   x1, -20
  div  x3, x1, x2
  CHK  307, x3, 6
  rem  x3, x1, x2
  CHK  308, x3, -2

  li   x1, -7
  li   x2, 2
  div  x3, x1, x2
  CHK  309, x3, -3                # not -4: truncation, not floor
  rem  x3, x1, x2
  CHK  310, x3, -1

  li   x1, 0x7FFFFFFF
  li   x2, -1
  div  x3, x1, x2
  CHK  311, x3, 0x80000001

  # ============ 4xx: spec edge cases ============
  # divide by zero: q = all ones, r = dividend (both signed and unsigned)
  li   x1, 1234
  li   x2, 0
  divu x3, x1, x2
  CHK  401, x3, -1
  remu x3, x1, x2
  CHK  402, x3, 1234
  div  x3, x1, x2
  CHK  403, x3, -1
  rem  x3, x1, x2
  CHK  404, x3, 1234

  li   x1, -20
  div  x3, x1, x2
  CHK  405, x3, -1
  rem  x3, x1, x2
  CHK  406, x3, -20

  li   x1, 0
  divu x3, x1, x2
  CHK  407, x3, -1
  remu x3, x1, x2
  CHK  408, x3, 0

  # signed overflow: -2^31 / -1 = -2^31, remainder 0
  li   x1, 0x80000000
  li   x2, -1
  div  x3, x1, x2
  CHK  409, x3, 0x80000000
  rem  x3, x1, x2
  CHK  410, x3, 0
  # same operands unsigned: no overflow
  divu x3, x1, x2
  CHK  411, x3, 0
  remu x3, x1, x2
  CHK  412, x3, 0x80000000

  # ============ 5xx: pipeline hazards around the multi-cycle divider ============
  # dependent use on the very next instruction (EX/MEM forward)
  li   x1, 100
  li   x2, 7
  divu x3, x1, x2
  add  x4, x3, x0
  CHK  501, x4, 14

  # dependent use two instructions later (MEM/WB forward)
  divu x3, x1, x2
  addi x5, x0, 1
  add  x4, x3, x5
  CHK  502, x4, 15

  # back-to-back divides, second depends on first
  divu x3, x1, x2                 # 14
  divu x4, x3, x2                 # 2
  CHK  503, x4, 2

  # div then rem of the same operands (gcc's q=a/b; r=a%b pattern)
  divu x3, x1, x2
  remu x4, x1, x2
  CHK  504, x3, 14
  CHK  505, x4, 2

  # rem then div, rem result used by div
  remu x3, x1, x2                 # 2
  divu x4, x1, x3                 # 50
  CHK  506, x4, 50

  # rd == rs1
  li   x6, 1000
  li   x7, 10
  divu x6, x6, x7
  CHK  507, x6, 100
  # rd == rs2
  li   x6, 1000
  li   x7, 10
  remu x7, x6, x7
  CHK  508, x7, 0

  # independent instructions right after a divide must not be lost or doubled
  li   x8, 0
  divu x3, x1, x2
  addi x8, x8, 1
  addi x8, x8, 1
  addi x8, x8, 1
  CHK  509, x8, 3
  CHK  510, x3, 14

  # load-use into a divide (HDU stall, then divider stall)
  li   x9, 0x6000                 # scratch RAM, well above .text
  li   x10, 81
  sw   x10, 0(x9)
  lw   x11, 0(x9)
  divu x12, x11, x2               # 81/7 = 11
  CHK  511, x12, 11

  # divide result as store data, then reload
  remu x13, x11, x2               # 81%7 = 4
  sw   x13, 4(x9)
  lw   x14, 4(x9)
  CHK  512, x14, 4

  # divide result used as a store address
  li   x15, 0xE000
  li   x16, 2
  divu x17, x15, x16              # 0x7000
  sw   x10, 0(x17)
  lw   x18, 0(x17)
  CHK  513, x18, 81

  # divide result feeding a branch (taken and not-taken)
  divu x3, x1, x2                 # 14
  li   x19, 14
  bne  x3, x19, fail_branch
  remu x3, x1, x2                 # 2
  beq  x3, x19, fail_branch

  # divide inside a loop (branch predictor + stall interaction)
  li   x20, 5                     # loop count
  li   x21, 0                     # accumulator
  li   x22, 1000
loop:
  divu x23, x22, x20              # 1000/5,1000/4,1000/3,1000/2,1000/1
  add  x21, x21, x23
  addi x20, x20, -1
  bnez x20, loop
  CHK  514, x21, 2283             # 200+250+333+500+1000

  # divide immediately after a taken jump target
  j    1f
  nop
1:
  divu x24, x1, x2
  CHK  515, x24, 14

  # mul right after div, depending on it
  divu x3, x1, x2                 # 14
  mul  x4, x3, x3                 # 196
  CHK  516, x4, 196

  # -------- all checks passed --------
  li   x29, 0x600D600D
  j    done

fail_branch:
  li   x31, 599
fail:
  li   x29, 0xBAD0BAD0

done:
  li   x1, 0xFFFDFFFC
  li   x2, 0xC0DEDEAD
  sw   x2, 0(x1)                  # proc_tb +halt_watch stops here
halt:
  j    halt
