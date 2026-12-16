/* Bare-metal RV32I/IM C startup for EEMBC CoreMark v1.0
 * Initializes stack in top of 256KB DRAM, clears .bss, calls main(),
 * and writes PASS(1) or FAIL((err<<1)|1) to HTIF tohost (0x8013_FF00).
 */
.section .text.init
.global _start

_start:
    /* Set stack pointer to 0x8013_E000 (below tohost @ 0x8013_FF00) */
    lui  sp, 0x8013E

    /* Zero .bss section */
    la   t0, __bss_start
    la   t1, __bss_end
bss_loop:
    bgeu t0, t1, bss_done
    sw   zero, 0(t0)
    addi t0, t0, 4
    j    bss_loop
bss_done:

    /* Call CoreMark main(); returns 0 iff ALL EEMBC CRC16 checksums pass */
    call main

    /* Store main() return code in DRAM[1] (0x8010_0004) */
    lui  t2, 0x80100
    sw   a0, 4(t2)

    bne  a0, zero, coremark_fail
    li   t3, 1
    sw   t3, 0(t2)
    la   t4, tohost
    sw   t3, 0(t4)
1:  j    1b

coremark_fail:
    slli t3, a0, 1
    ori  t3, t3, 1
    la   t4, tohost
    sw   t3, 0(t4)
2:  j    2b
