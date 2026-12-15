# Minimal closed-loop test: compute 1 + 2 + ... + 100 = 5050 (0x13ba)
.section .text.init
.global _start

_start:
    li   t0, 1              # i = 1
    li   t1, 100            # limit = 100
    li   a0, 0              # sum = 0

loop:
    add  a0, a0, t0         # sum += i
    addi t0, t0, 1          # i++
    ble  t0, t1, loop       # while (i <= 100)

    # Check sum == 5050
    li   t2, 5050
    bne  a0, t2, fail

    # Store result to DRAM[1] (0x8010_0004) and PASS marker 1 to DRAM[0] (0x8010_0000)
    lui  t3, 0x80100
    sw   a0, 4(t3)
    li   t4, 1
    sw   t4, 0(t3)

    # Signal HTIF tohost PASS (1)
    la   t5, tohost
    sw   t4, 0(t5)
1:  j    1b

fail:
    li   t4, 3              # fail code = (1 << 1) | 1
    la   t5, tohost
    sw   t4, 0(t5)
2:  j    2b
