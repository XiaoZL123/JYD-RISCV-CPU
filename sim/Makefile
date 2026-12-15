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

.PHONY: all build sw test clean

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
	@echo "  ALL DIFFTEST REGRESSIONS PASSED!"
	@echo "============================================================"

clean:
	rm -rf $(BUILD_DIR)
