# 65521-round high-density integer rolling-signature benchmark (RV32I)
# Mirrors JYD preliminary 65521-round rolling-hash loop (ALU + shifts + branches + DRAM R/W).

.section .text.init
.global _start

_start:
    lui  s0, 0x80100            # DRAM base = 0x8010_0000
    addi s1, s0, 0x200          # 256-word scratch ring buffer @ 0x8010_0200

    # Initialize 16 words in scratch buffer
    li   t0, 0
    li   t1, 16
    li   t2, 0x13579BDF
init_loop:
    slli t3, t0, 2
    add  t4, s1, t3
    sw   t2, 0(t4)
    slli t5, t2, 5
    srli t6, t2, 3
    xor  t2, t5, t6
    addi t2, t2, 17
    addi t0, t0, 1
    blt  t0, t1, init_loop

    # 65521 rounds rolling signature (65521 = 0xFFF1)
    li   a0, 0x2468ACE1         # rolling signature
    li   t0, 0                  # round counter
    li   t1, 65521              # exact JYD round count

round_loop:
    andi t2, t0, 15             # index = round & 15
    slli t2, t2, 2
    add  t3, s1, t2
    lw   t4, 0(t3)              # Load from DRAM (exercises Load-Use / D-Bus)
    xor  a0, a0, t4
    slli t5, a0, 7
    srli t6, a0, 11
    xor  a0, t5, t6
    add  a0, a0, t0
    andi t5, a0, 1
    beq  t5, zero, skip_mix     # Data-dependent branch (exercises branch predictor)
    sub  a0, a0, t4
    addi a0, a0, 0x5A5
skip_mix:
    sw   a0, 0(t3)              # Store updated state back to DRAM
    addi t0, t0, 1
    blt  t0, t1, round_loop

    # Store final rolling signature to DRAM[1] (0x8010_0004) and PASS=1 to DRAM[0] & tohost
    sw   a0, 4(s0)
    li   t4, 1
    sw   t4, 0(s0)
    la   t5, tohost
    sw   t4, 0(t5)
1:  j    1b
