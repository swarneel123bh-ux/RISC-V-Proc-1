// riscv_test.h -- minimal bare-metal environment for riscv-tests on this core.
//
// Replaces riscv-tests' env/p/riscv_test.h, which needs CSRs and trap setup
// (mtvec, mhartid, mret) that the core does not have before Phase 2.5. The
// rv32um tests only need: an entry point, TESTNUM, and pass/fail hooks.
//
// Result is reported the same way as the other self-checking asm tests
// (software/asm_report.inc): one UART line "<TEST_NAME> PASS" or
// "<TEST_NAME> FAIL <test number in hex>", then the proc_tb halt sentinel.
// Registers too: x29 = 0x600D600D pass, 0xBAD0BAD0 fail, x31 = failing test.
//
// TEST_NAME must be defined on the command line, e.g. -DTEST_NAME='"div"'.

#ifndef _ENV_PROC_RISCV_TEST_H
#define _ENV_PROC_RISCV_TEST_H

#ifndef TEST_NAME
#error "define TEST_NAME, e.g. -DTEST_NAME='\"div\"'"
#endif

#define TESTNUM gp

#define RVTEST_RV32U .macro init; .endm
#define RVTEST_RV64U .macro init; .endm

.include "asm_report.inc"

#define RVTEST_CODE_BEGIN       \
        .section .text.init;    \
        .align 2;               \
        .globl _start;          \
_start:                         \
        li x29, 0;              \
        li TESTNUM, 0;          \
        init;

#define RVTEST_CODE_END         \
1:      j 1b;

#define RVTEST_PASS             \
        li x29, 0x600D600D;     \
        li x31, 0;              \
        j _rvtest_report;

#define RVTEST_FAIL             \
        li x29, 0xBAD0BAD0;     \
        mv x31, TESTNUM;        \
        j _rvtest_report;

// Report block, emitted once in the data-begin hook so it sits after the code.
#define RVTEST_DATA_BEGIN       \
        .text;                  \
_rvtest_report:                 \
        REPORT TEST_NAME;       \
2:      j 2b;                   \
        .data;                  \
        .align 4;               \
        .global begin_signature; \
begin_signature:

#define RVTEST_DATA_END         \
        .align 4;               \
        .global end_signature;  \
end_signature:

#endif
