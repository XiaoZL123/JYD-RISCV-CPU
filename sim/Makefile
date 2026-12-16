# Verilator + Spike DiffTest Regression Makefile
ROOT      := $(abspath ..)
RTL_DIR   := $(ROOT)/rtl/core
SW_DIR    := $(ROOT)/sw
BUILD_DIR := build
DUT_BIN   := $(BUILD_DIR)/Vjyd_core

RTL_SRCS  := \
	$(RTL_DIR)/jyd_pkg.sv \
	$(RTL_DIR)/regfile.sv \
	$(RTL_DIR)/alu.sv \
	$(RTL_DIR)/id_stage.sv \
	$(RTL_DIR)/ex_stage.sv \
	$(RTL_DIR)/mem_stage.sv \
	$(RTL_DIR)/wb_stage.sv \
	$(RTL_DIR)/if_stage.sv \
	$(RTL_DIR)/hazard_ctrl.sv \
	$(RTL_DIR)/jyd_core.sv

VERILATOR_FLAGS := --cc --exe --build -j 0 --sv -Wall -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM \
                   --top-module jyd_core --Mdir $(BUILD_DIR) -o Vjyd_core

TESTS     := sum100 rv32i_full
ISA       ?= rv32i

.PHONY: all build sw test test-official test-coremark test-65521 test-all clean

all: test

sw:
	@$(MAKE) -C $(SW_DIR) all

build: $(RTL_SRCS) tb_core.cpp
	@mkdir -p $(BUILD_DIR)
	verilator $(VERILATOR_FLAGS) $(RTL_SRCS) tb_core.cpp

test: sw build
	@for t in $(TESTS); do \
		echo "------------------------------------------------------------"; \
		python3 difftest_spike.py \
			--dut $(DUT_BIN) \
			--elf $(SW_DIR)/build/$$t/$$t.elf \
			--irom $(SW_DIR)/build/$$t/$${t}_irom.hex \
			--dram $(SW_DIR)/build/$$t/$${t}_dram.hex \
			--isa $(ISA) || exit 1; \
	done
	@echo "============================================================"
	@echo "  ALL BASIC DIFFTEST REGRESSIONS PASSED!"
	@echo "============================================================"

test-official: build
	python3 run_riscv_tests.py --suite rv32ui --isa $(ISA)

test-coremark: build
	@$(MAKE) -C $(SW_DIR)/coremark_port all ARCH=$(ISA) ITER=1
	@spike --isa=$(ISA) -m0x80000000:0x200000 $(SW_DIR)/build/coremark_$(ISA)/coremark.elf
	@$(DUT_BIN) --irom $(SW_DIR)/build/coremark_$(ISA)/coremark_irom.hex \
	            --dram $(SW_DIR)/build/coremark_$(ISA)/coremark_dram.hex \
	            --max-cycles 5000000

test-65521: build
	@mkdir -p $(SW_DIR)/build/bench_65521
	@riscv-none-elf-gcc -march=$(ISA) -mabi=ilp32 -nostdlib -nostartfiles -ffreestanding -O0 \
		-T $(SW_DIR)/common/link.ld $(SW_DIR)/tests/bench_65521/main.S -o $(SW_DIR)/build/bench_65521/bench_65521.elf
	@riscv-none-elf-objcopy -O binary -j .text $(SW_DIR)/build/bench_65521/bench_65521.elf $(SW_DIR)/build/bench_65521/bench_65521_irom.bin
	@riscv-none-elf-objcopy -O binary -j .data $(SW_DIR)/build/bench_65521/bench_65521.elf $(SW_DIR)/build/bench_65521/bench_65521_dram.bin
	@python3 $(SW_DIR)/scripts/elf2mem.py --bin $(SW_DIR)/build/bench_65521/bench_65521_irom.bin --hex $(SW_DIR)/build/bench_65521/bench_65521_irom.hex --coe $(SW_DIR)/build/bench_65521/bench_65521_irom.coe --words 16384
	@python3 $(SW_DIR)/scripts/elf2mem.py --bin $(SW_DIR)/build/bench_65521/bench_65521_dram.bin --hex $(SW_DIR)/build/bench_65521/bench_65521_dram.hex --coe $(SW_DIR)/build/bench_65521/bench_65521_dram.coe --words 65536
	@spike --isa=$(ISA) -m0x80000000:0x200000 $(SW_DIR)/build/bench_65521/bench_65521.elf
	@$(DUT_BIN) --irom $(SW_DIR)/build/bench_65521/bench_65521_irom.hex \
	            --dram $(SW_DIR)/build/bench_65521/bench_65521_dram.hex \
	            --max-cycles 5000000

test-all: test test-official test-coremark test-65521

clean:
	rm -rf $(BUILD_DIR)
