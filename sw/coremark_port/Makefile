# Build Official EEMBC CoreMark v1.0 for bare-metal RV32I / RV32IM
PREFIX   ?= riscv-none-elf-
CC        = $(PREFIX)gcc
OBJCOPY   = $(PREFIX)objcopy
OBJDUMP   = $(PREFIX)objdump

ARCH     ?= rv32i
ABI      ?= ilp32
ITER     ?= 1

CM_DIR   := ../third_party/coremark
BUILD    := ../build/coremark_$(ARCH)

CFLAGS   := -march=$(ARCH) -mabi=$(ABI) -O2 -ffreestanding -nostdlib -nostartfiles \
            -DITERATIONS=$(ITER) -DVALIDATION_RUN=1 -DFLAGS_STR="\"-O2 -march=$(ARCH)\"" \
            -I. -I$(CM_DIR)
LDFLAGS  := -T link_coremark.ld -lgcc

SRCS     := crt0.S core_portme.c \
            $(CM_DIR)/core_list_join.c \
            $(CM_DIR)/core_main.c \
            $(CM_DIR)/core_matrix.c \
            $(CM_DIR)/core_state.c \
            $(CM_DIR)/core_util.c

.PHONY: all clean

all:
	@mkdir -p $(BUILD)
	$(CC) $(CFLAGS) $(SRCS) $(LDFLAGS) -o $(BUILD)/coremark.elf
	$(OBJDUMP) -d $(BUILD)/coremark.elf > $(BUILD)/coremark.dis
	$(OBJCOPY) -O binary -j .text $(BUILD)/coremark.elf $(BUILD)/coremark_irom.bin
	$(OBJCOPY) -O binary -j .data $(BUILD)/coremark.elf $(BUILD)/coremark_dram.bin
	python3 ../scripts/elf2mem.py --bin $(BUILD)/coremark_irom.bin --hex $(BUILD)/coremark_irom.hex --coe $(BUILD)/coremark_irom.coe --words 16384
	python3 ../scripts/elf2mem.py --bin $(BUILD)/coremark_dram.bin --hex $(BUILD)/coremark_dram.hex --coe $(BUILD)/coremark_dram.coe --words 65536
	@echo "[COREMARK OK] Built $(BUILD)/coremark.{elf,hex,coe} (ARCH=$(ARCH), ITER=$(ITER))"

clean:
	rm -rf $(BUILD)
