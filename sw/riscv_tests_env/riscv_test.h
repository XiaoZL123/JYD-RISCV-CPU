#ifndef _ENV_JYD_RISCV_TEST_H
#define _ENV_JYD_RISCV_TEST_H

/* Bare-metal RV32I/IM environment header for official riscv-software-src/riscv-tests.
 * Executes official isa/rv32ui and isa/rv32um test suites untouched on BOTH Spike and jyd_core.
 * Memory map: IROM @ 0x8000_0000, DRAM @ 0x8010_0000, HTIF tohost @ 0x8013_FF00.
 */

#define TESTNUM x3
#define RVTEST_RV32U
#define RVTEST_RV32M
#define RVTEST_RV32UF
#define RVTEST_RV64U
#define RVTEST_RV64M

#define RVTEST_CODE_BEGIN \
    .section .text.init; \
    .align 2; \
    .globl _start; \
_start:

#define RVTEST_PASS \
    li   x3, 1; \
    la   x31, tohost; \
    sw   x3, 0(x31); \
1:  j    1b;

#define RVTEST_FAIL \
    slli x3, x3, 1; \
    ori  x3, x3, 1; \
    la   x31, tohost; \
    sw   x3, 0(x31); \
1:  j    1b;

#define RVTEST_CODE_END

#define RVTEST_DATA_BEGIN \
    .data; \
    .align 4;

#define RVTEST_DATA_END

#endif
