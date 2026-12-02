# asm_report.inc -- UART result report for the self-checking asm tests.
#
# Usage, at the end of a test (after x29/x31 are final):
#     REPORT "M-ASM"
# Prints "<tag> PASS\n" when x29 == 0x600D600D, otherwise
# "<tag> FAIL <x31 as 8 hex digits>\n", then stores the halt sentinel and
# spins. Clobbers x1-x4, x6-x7. Works in simulation (console) and on the board.

.equ UART_TX_ADDR,     0xFFFF0000
.equ UART_STATUS_ADDR, 0xFFFF0008
.equ UART_TX_FULL,     0x8
.equ UART_TX_EMPTY,    0x4

# putc of the byte in x3; uses x1, x2
.macro PUTC_X3
  li   x1, UART_STATUS_ADDR
91:
  lw   x2, 0(x1)
  andi x2, x2, UART_TX_FULL
  bnez x2, 91b
  li   x1, UART_TX_ADDR
  sw   x3, 0(x1)
.endm

.macro PUTS str
  la   x4, 92f
93:
  lbu  x3, 0(x4)
  beqz x3, 94f
  PUTC_X3
  addi x4, x4, 1
  j    93b
  .pushsection .rodata
92:
  .asciz "\str"
  .popsection
94:
.endm

.macro REPORT tag
  PUTS "\tag"
  li   x6, 0x600D600D
  bne  x29, x6, 95f
  PUTS " PASS\n"
  j    97f
95:
  PUTS " FAIL "
  li   x6, 28                     # print x31 as 8 hex digits
96:
  srl  x3, x31, x6
  andi x3, x3, 0xF
  addi x3, x3, '0'
  li   x7, '9'
  ble  x3, x7, 98f
  addi x3, x3, 7                  # 'A' - '9' - 1
98:
  PUTC_X3
  addi x6, x6, -4
  bgez x6, 96b
  li   x3, '\n'
  PUTC_X3
97:
  li   x1, UART_STATUS_ADDR       # drain TX buffer before the halt sentinel
99:
  lw   x2, 0(x1)
  andi x2, x2, UART_TX_EMPTY
  beqz x2, 99b
  li   x1, 0xFFFDFFFC
  li   x2, 0xC0DEDEAD
  sw   x2, 0(x1)                  # proc_tb +halt_watch; ignored by hardware
.endm
