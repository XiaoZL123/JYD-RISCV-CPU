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
	$(RTL_DIR)/mul_div.sv \
	$(RTL_DIR)/id_stage.sv \
	$(RTL_DIR)/ex_stage.sv \
	$(RTL_DIR)/mem_stage.sv \
	$(RTL_DIR)/mem2_stage.sv \
	$(RTL_DIR)/wb_stage.sv \
	$(RTL_DIR)/if_stage.sv \
	$(RTL_DIR)/hazard_ctrl.sv \
	$(RTL_DIR)/jyd_core.sv

VERILATOR_FLAGS := --cc --exe --build -j 0 --sv -Wall -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM \
                   --top-module jyd_core --Mdir $(BUILD_DIR) -o Vjyd_core

TESTS     := sum100 rv32i_full rv32im_full
ISA       ?= rv32im

.PHONY: all build sw test test-official test-coremark test-65521 test-board test-all clean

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
	python3 run_riscv_tests.py --suite all --isa $(ISA)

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

test-board: build
	@mkdir -p $(BUILD_DIR)/board_sim
	verilator --cc --exe --build -j 0 --sv -Wall -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-PINCONNECTEMPTY \
		--top-module ax7020_board_top --Mdir $(BUILD_DIR)/board_sim/obj -o Vax7020_board_top \
		$(RTL_SRCS) $(ROOT)/rtl/periph/uart_tx.sv $(ROOT)/fpga/ax7020/ax7020_board_top.sv $(CURDIR)/tb_ax7020_board.cpp
	@python3 -c "import pathlib; r=pathlib.Path('$(SW_DIR)/build/rv32im_full'); o=pathlib.Path('$(BUILD_DIR)/board_sim'); ir=[l.strip() for l in (r/'rv32im_full_irom.hex').read_text().splitlines() if l.strip()]; ir+=['00000013']*(16384-len(ir)); (o/'irom_init.hex').write_text('\n'.join(ir)+'\n'); dr=[l.strip() for l in (r/'rv32im_full_dram.hex').read_text().splitlines() if len(l.strip())==8]; b=[[],[],[],[]]; [(b[3].append(w[0:2]),b[2].append(w[2:4]),b[1].append(w[4:6]),b[0].append(w[6:8])) for w in dr]; [(o/f'dram_b{i}.hex').write_text('\n'.join(b[i]+['00']*(65536-len(b[i])))+'\n') for i in range(4)]"
	@(cd $(BUILD_DIR)/board_sim && ./obj/Vax7020_board_top --max-cycles 350000 --expect-d1 0x51d7)
	@python3 -c "import pathlib; r=pathlib.Path('$(SW_DIR)/build/coremark_rv32im'); o=pathlib.Path('$(BUILD_DIR)/board_sim'); ir=[l.strip() for l in (r/'coremark_irom.hex').read_text().splitlines() if l.strip()]; ir+=['00000013']*(16384-len(ir)); (o/'irom_init.hex').write_text('\n'.join(ir)+'\n'); dr=[l.strip() for l in (r/'coremark_dram.hex').read_text().splitlines() if len(l.strip())==8]; b=[[],[],[],[]]; [(b[3].append(w[0:2]),b[2].append(w[2:4]),b[1].append(w[4:6]),b[0].append(w[6:8])) for w in dr]; [(o/f'dram_b{i}.hex').write_text('\n'.join(b[i]+['00']*(65536-len(b[i])))+'\n') for i in range(4)]"
	@(cd $(BUILD_DIR)/board_sim && ./obj/Vax7020_board_top --max-cycles 900000 --expect-d1 0)

test-all: test test-official test-coremark test-65521 test-board

clean:
	rm -rf $(BUILD_DIR)
