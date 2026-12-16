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
    } > IROM

    /* Harvard architecture: place .rodata in DRAM so D-Bus loads read const tables cleanly */
    .data 0x80100000 : {
        . = ALIGN(4);
        /* Reserve first 8 bytes (0x8010_0000, 0x8010_0004) for PASS/return markers */
        LONG(0);
        LONG(0);
        *(.rodata*)
        *(.srodata*)
        *(.data*)
        *(.sdata*)
    } > DRAM

    .bss (NOLOAD) : {
        . = ALIGN(4);
        __bss_start = .;
        *(.bss*)
        *(.sbss*)
        *(COMMON)
        . = ALIGN(4);
        __bss_end = .;
    } > DRAM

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
