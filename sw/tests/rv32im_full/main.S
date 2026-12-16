# Comprehensive RV32M (8 instructions) + Pipeline Hazard & Corner-Case Self-Test
# Tests: MUL, MULH, MULHSU, MULHU, DIV, DIVU, REM, REMU
# Edge cases: div-by-0, -2^31 / -1 overflow, -2^31 * -2^31, x0 destination,
#             Load-Use -> MUL/DIV, MUL/DIV -> immediate ALU/Branch/Store forwarding,
#             and a 256-round mixed M-extension rolling signature.

.section .text.init
.global _start

.macro CHECK reg, expect, errcode
    li   t6, \expect
    bne  \reg, t6, fail_\errcode
.endm

_start:
    lui  s0, 0x80100            # DRAM base = 0x8010_0000
    addi s1, s0, 0x100          # scratch = 0x8010_0100

    # ------------------------------------------------------------------
    # 1. MUL / MULH / MULHSU / MULHU corner cases
    # ------------------------------------------------------------------
    li   a0, 12345
    li   a1, -6789
    mul  t0, a0, a1             # -83810205 = 0xFB012863
    CHECK t0, 0xFB012863, 1
    mulh t1, a0, a1             # -1 = 0xFFFFFFFF
    CHECK t1, 0xFFFFFFFF, 2

    # -2^31 * -2^31 = +2^62 = 0x4000_0000_0000_0000
    li   a0, 0x80000000
    mul  t0, a0, a0
    CHECK t0, 0x00000000, 3
    mulh t1, a0, a0
    CHECK t1, 0x40000000, 4
    mulhu t2, a0, a0            # 2^31 * 2^31 = 2^62 -> 0x40000000
    CHECK t2, 0x40000000, 5
    mulhsu t3, a0, a0           # (-2^31) * (+2^31) = -2^62 = 0xC0000000_00000000
    CHECK t3, 0xC0000000, 6

    # (-1) * 0xFFFFFFFF: signed*signed=+1, signed*unsigned=-2^32+1, unsigned*unsigned=2^64-2^33+1
    li   a0, -1
    li   a1, 0xFFFFFFFF
    mul    t0, a0, a1
    CHECK  t0, 0x00000001, 7
    mulh   t1, a0, a1
    CHECK  t1, 0x00000000, 8
    mulhsu t2, a0, a1
    CHECK  t2, 0xFFFFFFFF, 9
    mulhu  t3, a0, a1
    CHECK  t3, 0xFFFFFFFE, 10

    # Large mixed positive/negative multiply
    li   a0, 0x7FFFFFFF
    li   a1, 0x80000001
    mul    t0, a0, a1           # (2^31-1)*(-2^31+1) = -(2^31-1)^2 = -2^62 + 2^32 - 1
    CHECK  t0, 0xFFFFFFFF, 11
    mulh   t1, a0, a1
    CHECK  t1, 0xC0000000, 12
    mulhsu t2, a0, a1           # (2^31-1)*(2^31+1) = 2^62 - 1 = 0x3FFFFFFF_FFFFFFFF
    CHECK  t2, 0x3FFFFFFF, 13
    mulhu  t3, a0, a1
    CHECK  t3, 0x3FFFFFFF, 14

    # ------------------------------------------------------------------
    # 2. DIV / DIVU / REM / REMU normal & signed combinations
    # ------------------------------------------------------------------
    li   a0, -7
    li   a1, 3
    div  t0, a0, a1             # -2
    CHECK t0, -2, 15
    rem  t1, a0, a1             # -1
    CHECK t1, -1, 16

    li   a0, 7
    li   a1, -3
    div  t0, a0, a1             # -2
    CHECK t0, -2, 17
    rem  t1, a0, a1             # +1
    CHECK t1, 1, 18

    li   a0, -7
    li   a1, -3
    div  t0, a0, a1             # +2
    CHECK t0, 2, 19
    rem  t1, a0, a1             # -1
    CHECK t1, -1, 20

    # Unsigned full-range 0xFFFFFFFF / 3 = 0x55555555 rem 0
    li   a0, 0xFFFFFFFF
    li   a1, 3
    divu t0, a0, a1
    CHECK t0, 0x55555555, 21
    remu t1, a0, a1
    CHECK t1, 0, 22

    # Unsigned 0xFFFFFFFE / 0x80000000 = 1 rem 0x7FFFFFFE
    li   a0, 0xFFFFFFFE
    li   a1, 0x80000000
    divu t0, a0, a1
    CHECK t0, 1, 23
    remu t1, a0, a1
    CHECK t1, 0x7FFFFFFE, 24

    # Dividend < Divisor (early-out check)
    li   a0, 123
    li   a1, 456
    div  t0, a0, a1
    CHECK t0, 0, 25
    rem  t1, a0, a1
    CHECK t1, 123, 26
    divu t2, a0, a1
    CHECK t2, 0, 27
    remu t3, a0, a1
    CHECK t3, 123, 28

    # ------------------------------------------------------------------
    # 3. RISC-V Mandatory Edge Cases: Div-by-Zero & Signed Overflow
    # ------------------------------------------------------------------
    li   a0, 0x12345678
    li   a1, 0
    div  t0, a0, a1             # -1
    CHECK t0, 0xFFFFFFFF, 29
    divu t1, a0, a1             # 2^32 - 1
    CHECK t1, 0xFFFFFFFF, 30
    rem  t2, a0, a1             # dividend
    CHECK t2, 0x12345678, 31
    remu t3, a0, a1             # dividend
    CHECK t3, 0x12345678, 32

    li   a0, 0x80000000         # -2^31
    li   a1, -1                 # 0xFFFFFFFF
    div  t0, a0, a1             # overflow -> -2^31
    CHECK t0, 0x80000000, 33
    rem  t1, a0, a1             # overflow -> 0
    CHECK t1, 0x00000000, 34
    divu t2, a0, a1             # unsigned 0x80000000 / 0xFFFFFFFF -> 0
    CHECK t2, 0x00000000, 35
    remu t3, a0, a1             # unsigned 0x80000000 % 0xFFFFFFFF -> 0x80000000
    CHECK t3, 0x80000000, 36

    # -2^31 / 2 and -2^31 / -2^31
    li   a1, 2
    div  t0, a0, a1
    CHECK t0, 0xC0000000, 37
    div  t1, a0, a0
    CHECK t1, 1, 38
    rem  t2, a0, a0
    CHECK t2, 0, 39

    # ------------------------------------------------------------------
    # 4. Pipeline Hazards: x0 dest, Load-Use -> MUL/DIV, Back-to-Back Forwarding
    # ------------------------------------------------------------------
    li   a0, 17
    li   a1, 19
    mul  x0, a0, a1
    div  x0, a0, a1
    bne  x0, zero, fail_40

    sw   a0, 0(s1)
    sw   a1, 4(s1)
    lw   t0, 0(s1)
    lw   t1, 4(s1)              # Load-Use directly into MUL!
    mul  t2, t0, t1             # 17 * 19 = 323
    addi t3, t2, 7              # Immediate RAW after MUL -> 330
    div  t4, t3, t0             # Immediate RAW into DIV -> 330 / 17 = 19
    rem  t5, t3, t0             # Back-to-back DIV -> REM -> 330 % 17 = 7
    mul  t4, t4, t0             # 19 * 17 = 323
    add  t4, t4, t5             # 323 + 7 = 330
    CHECK t4, 330, 41

    # Immediate branch on MUL/DIV result
    li   a0, 100
    li   a1, 10
    div  t0, a0, a1
    bne  t0, a1, fail_42

    # ------------------------------------------------------------------
    # 5. 256-Round Mixed RV32M Rolling Signature
    # ------------------------------------------------------------------
    li   a0, 0x13572468
    li   t0, 1
    li   t1, 257
m_loop:
    mul  t2, a0, t0
    mulh t3, a0, t0
    xor  a0, t2, t3
    addi t4, t0, 13
    divu t5, a0, t4
    remu t6, a0, t4
    add  a0, t5, t6
    addi a0, a0, 0x3C3
    addi t0, t0, 1
    blt  t0, t1, m_loop

    # Store final rolling signature to DRAM[1] and PASS=1 to DRAM[0] & tohost
    sw   a0, 4(s0)
    li   t4, 1
    sw   t4, 0(s0)
    la   t5, tohost
    sw   t4, 0(t5)
1:  j    1b

.irp code, 1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38,39,40,41,42
fail_\code:
    li   t4, ((\code << 1) | 1)
    la   t5, tohost
    sw   t4, 0(t5)
    j    fail_\code
.endr
