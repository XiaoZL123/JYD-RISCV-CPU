# Comprehensive RV32I 37-instruction + pipeline hazard & boundary test
# Covers: all 37 RV32I ops, x0 immutability, all subword byte/half offsets (0..3)
#         with negative MSB sign-extension, shift mask rs2[4:0], RAW forwarding,
#         Load-Use stalls, signed/unsigned branches, JAL/JALR LSB clearing.

.section .text.init
.global _start

.macro CHECK reg, expect, errcode
    li   t6, \expect
    bne  \reg, t6, fail_\errcode
.endm

_start:
    # ------------------------------------------------------------------
    # 1. x0 immutability + U-type (LUI, AUIPC)
    # ------------------------------------------------------------------
    addi x0, x0, 123
    bne  x0, zero, fail_1

    lui  t0, 0x12345
    CHECK t0, 0x12345000, 2

    auipc t1, 0
    # _start = 0x80000000; check t1 is in IROM range [0x80000000, 0x80001000)
    lui  t2, 0x80000
    bltu t1, t2, fail_3
    lui  t2, 0x80001
    bgeu t1, t2, fail_3

    # ------------------------------------------------------------------
    # 2. I-type ALU & Shift (ADDI, SLTI, SLTIU, XORI, ORI, ANDI, SLLI, SRLI, SRAI)
    # ------------------------------------------------------------------
    li   s0, -10
    addi s1, s0, 25             # 15
    CHECK s1, 15, 4

    slti  s2, s0, 5             # -10 < 5 -> 1
    CHECK s2, 1, 5
    slti  s2, s1, 5             # 15 < 5 -> 0
    CHECK s2, 0, 5
    sltiu s2, s0, 5             # 0xFFFFFFF6 < 5 (unsigned) -> 0
    CHECK s2, 0, 6
    sltiu s2, s1, 20            # 15 < 20 (unsigned) -> 1
    CHECK s2, 1, 6

    li   s3, 0x000000F0
    xori s4, s3, 0x0AA          # 0x5A
    CHECK s4, 0x5A, 7
    ori  s4, s3, 0x00F          # 0xFF
    CHECK s4, 0xFF, 8
    andi s4, s3, 0x03C          # 0x30
    CHECK s4, 0x30, 9

    li   s3, 0x80000010
    slli s4, s3, 4              # 0x00000100
    CHECK s4, 0x00000100, 10
    srli s4, s3, 4              # 0x08000001
    CHECK s4, 0x08000001, 11
    srai s4, s3, 4              # 0xF8000001 (sign-extended)
    CHECK s4, 0xF8000001, 12

    # ------------------------------------------------------------------
    # 3. R-type ALU & Shift masking (ADD, SUB, SLL, SLT, SLTU, XOR, SRL, SRA, OR, AND)
    # ------------------------------------------------------------------
    li   a0, 0x00000100
    li   a1, 0x00000025
    add  a2, a0, a1             # 0x125
    CHECK a2, 0x125, 13
    sub  a2, a1, a0             # -0xDB = 0xFFFFFF25
    CHECK a2, 0xFFFFFF25, 14

    # Shift amount masking: rs2 = 0xFFFFFFE4 -> low 5 bits = 4
    li   a3, 0xFFFFFFE4
    li   a4, 0x80000010
    sll  a5, a4, a3             # 0x00000100
    CHECK a5, 0x00000100, 15
    srl  a5, a4, a3             # 0x08000001
    CHECK a5, 0x08000001, 16
    sra  a5, a4, a3             # 0xF8000001
    CHECK a5, 0xF8000001, 17

    li   a0, -1
    li   a1, 1
    slt  a2, a0, a1             # signed: -1 < 1 -> 1
    CHECK a2, 1, 18
    sltu a2, a0, a1             # unsigned: 0xFFFFFFFF < 1 -> 0
    CHECK a2, 0, 19

    li   a0, 0xA5A55A5A
    li   a1, 0x0F0FF0F0
    xor  a2, a0, a1             # 0xAAAAAAAE? Wait: A5^0F=AA, 5A^F0=AA -> 0xAAAAAAAA
    CHECK a2, 0xAAAAAAAA, 20
    or   a2, a0, a1             # 0xAFAFFAFA
    CHECK a2, 0xAFAFFAFA, 21
    and  a2, a0, a1             # 0x05055050
    CHECK a2, 0x05055050, 22

    # ------------------------------------------------------------------
    # 4. Little-Endian Subword Stores & Loads at ALL offsets (0,1,2,3)
    #    Explicitly tests negative MSB bytes at offset 1, 2, 3!
    # ------------------------------------------------------------------
    lui  s5, 0x80100
    addi s5, s5, 0x100          # scratch base = 0x8010_0100

    li   t0, 0x8192A374         # byte0=0x74(+), byte1=0xA3(-), byte2=0x92(-), byte3=0x81(-)
    sw   t0, 0(s5)

    lw   t1, 0(s5)              # Load-Use immediately below!
    addi t2, t1, 0              # Load-Use hazard test (rs1)
    CHECK t2, 0x8192A374, 23

    # Test LB (signed) at offsets 0, 1, 2, 3
    lb   t1, 0(s5)
    CHECK t1, 0x00000074, 24
    lb   t1, 1(s5)
    CHECK t1, 0xFFFFFFA3, 25    # Catches wrong RawData[7] sign-ext bug!
    lb   t1, 2(s5)
    CHECK t1, 0xFFFFFF92, 26
    lb   t1, 3(s5)
    CHECK t1, 0xFFFFFF81, 27

    # Test LBU (unsigned) at offsets 0, 1, 2, 3
    lbu  t1, 0(s5)
    CHECK t1, 0x00000074, 28
    lbu  t1, 1(s5)
    CHECK t1, 0x000000A3, 29
    lbu  t1, 2(s5)
    CHECK t1, 0x00000092, 30
    lbu  t1, 3(s5)
    CHECK t1, 0x00000081, 31

    # Test LH / LHU at offsets 0 and 2
    lh   t1, 0(s5)              # 0xA374 -> negative -> 0xFFFFA374
    CHECK t1, 0xFFFFA374, 32
    lh   t1, 2(s5)              # 0x8192 -> negative -> 0xFFFF8192
    CHECK t1, 0xFFFF8192, 33
    lhu  t1, 0(s5)
    CHECK t1, 0x0000A374, 34
    lhu  t1, 2(s5)
    CHECK t1, 0x00008192, 35

    # Test SB at all 4 byte lanes & SH at both halfword lanes
    sw   zero, 4(s5)
    li   t0, 0x11
    sb   t0, 4(s5)
    li   t0, 0x22
    sb   t0, 5(s5)
    li   t0, 0x33
    sb   t0, 6(s5)
    li   t0, 0x44
    sb   t0, 7(s5)
    lw   t1, 4(s5)
    CHECK t1, 0x44332211, 36

    li   t0, 0xBEEF
    sh   t0, 4(s5)
    li   t0, 0xDEAD
    sh   t0, 6(s5)
    lw   t1, 4(s5)
    CHECK t1, 0xDEADBEEF, 37

    # Test lw x0 (must NOT cause bogus stall or overwrite x0)
    lw   x0, 4(s5)
    bne  x0, zero, fail_38

    # ------------------------------------------------------------------
    # 5. All 6 Branches (BEQ, BNE, BLT, BGE, BLTU, BGEU)
    # ------------------------------------------------------------------
    li   a0, -5
    li   a1, 5
    beq  a0, a1, fail_39
    bne  a0, a0, fail_39
    blt  a1, a0, fail_39        # 5 < -5 false
    bge  a0, a1, fail_39        # -5 >= 5 false
    bltu a0, a1, fail_39        # 0xFFFFFFFB < 5 false
    bgeu a1, a0, fail_39        # 5 >= 0xFFFFFFFB false

    beq  a0, a0, br_ok1
    j    fail_40
br_ok1:
    bne  a0, a1, br_ok2
    j    fail_40
br_ok2:
    blt  a0, a1, br_ok3
    j    fail_40
br_ok3:
    bge  a1, a0, br_ok4
    j    fail_40
br_ok4:
    bltu a1, a0, br_ok5
    j    fail_40
br_ok5:
    bgeu a0, a1, br_ok6
    j    fail_40
br_ok6:

    # ------------------------------------------------------------------
    # 6. JAL & JALR (including odd-address LSB clearing) + Back-to-Back Forwarding
    # ------------------------------------------------------------------
    li   a0, 10
    jal  ra, func_double        # returns 20 in a0
    CHECK a0, 20, 41

    # JALR with bit[0]=1 (must clear LSB per RV32I spec)
    la   t0, func_add7
    ori  t0, t0, 1
    jalr ra, t0, 0              # returns 27 in a0
    CHECK a0, 27, 42

    # Back-to-back EX->EX, MEM->EX, WB->ID forwarding chain
    li   t0, 1
    addi t1, t0, 2              # 3 (EX->EX)
    add  t2, t1, t0             # 4 (EX->EX + MEM->EX)
    add  t3, t2, t0             # 5 (EX->EX + WB->ID bypass)
    CHECK t3, 5, 43

    # All 37 instructions & hazards PASSED!
    lui  t3, 0x80100
    li   t4, 1
    sw   t4, 0(t3)
    la   t5, tohost
    sw   t4, 0(t5)
1:  j    1b

func_double:
    add  a0, a0, a0
    jalr zero, ra, 0

func_add7:
    addi a0, a0, 7
    jalr zero, ra, 0

.irp code, 1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38,39,40,41,42,43
fail_\code:
    li   t4, ((\code << 1) | 1)
    la   t5, tohost
    sw   t4, 0(t5)
    j    fail_\code
.endr
