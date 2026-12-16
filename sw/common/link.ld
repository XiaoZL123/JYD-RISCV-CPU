OUTPUT_ARCH("riscv")
ENTRY(_start)

MEMORY {
    IROM (rx)  : ORIGIN = 0x80000000, LENGTH = 64K
    DRAM (rwx) : ORIGIN = 0x80100000, LENGTH = 256K
}

SECTIONS {
    .text 0x80000000 : {
        *(.text.init)
        *(.text*)
        *(.rodata*)
    } > IROM

    .data 0x80100000 : {
        *(.data*)
        *(.sdata*)
    } > DRAM

    .bss : {
        *(.bss*)
        *(.sbss*)
        *(COMMON)
    } > DRAM

    /* HTIF tohost/fromhost at top of 256KB DRAM for Spike & Verilator exit */
    .tohost 0x8013FF00 : {
        . = ALIGN(64);
        tohost = .;
        LONG(0);
        LONG(0);
        . = ALIGN(64);
        fromhost = .;
        LONG(0);
        LONG(0);
    } > DRAM
}
