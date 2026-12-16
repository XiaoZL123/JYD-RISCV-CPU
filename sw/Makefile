# Build bare-metal RISC-V tests into .elf, .hex (Verilator), and .coe (Vivado)
PREFIX  ?= riscv-none-elf-
CC       = $(PREFIX)gcc
OBJCOPY  = $(PREFIX)objcopy
OBJDUMP  = $(PREFIX)objdump

ARCH    ?= rv32im
ABI     ?= ilp32
CFLAGS   = -march=$(ARCH) -mabi=$(ABI) -nostdlib -nostartfiles -ffreestanding -O0 -g
LDFLAGS  = -T common/link.ld

TESTS    = sum100 rv32i_full rv32im_full
BUILD    = build

.PHONY: all clean $(TESTS)

all: $(TESTS)

$(TESTS):
	@mkdir -p $(BUILD)/$@
	$(CC) $(CFLAGS) $(LDFLAGS) tests/$@/main.S -o $(BUILD)/$@/$@.elf
	$(OBJDUMP) -d $(BUILD)/$@/$@.elf > $(BUILD)/$@/$@.dis
	$(OBJCOPY) -O binary -j .text $(BUILD)/$@/$@.elf $(BUILD)/$@/$@_irom.bin
	$(OBJCOPY) -O binary -j .data $(BUILD)/$@/$@.elf $(BUILD)/$@/$@_dram.bin
	python3 scripts/elf2mem.py --bin $(BUILD)/$@/$@_irom.bin --hex $(BUILD)/$@/$@_irom.hex --coe $(BUILD)/$@/$@_irom.coe --words 16384
	python3 scripts/elf2mem.py --bin $(BUILD)/$@/$@_dram.bin --hex $(BUILD)/$@/$@_dram.hex --coe $(BUILD)/$@/$@_dram.coe --words 65536
	@echo "[SW OK] Built $(BUILD)/$@/$@.{elf,hex,coe}"

clean:
	rm -rf $(BUILD)
