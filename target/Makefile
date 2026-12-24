SHELL       := /bin/bash
.SHELLFLAGS := -o pipefail -c

TARGET_DIR := $(CURDIR)
BENDER     ?= bender
TOP        := tb

# Random seed value
SEED ?= 1

# Waveform type: fst, vcd
WAVEFORM ?= fst

VERILATOR_FLAGS  = --binary --assert -Wall -Wno-fatal
VERILATOR_FLAGS += -sv --timescale 1ns/1ps --top $(TOP)
VERILATOR_FLAGS += --trace-params --trace-structs
VERILATOR_FLAGS += --error-limit 10 --x-initial unique
VERILATOR_FLAGS += --Mdir works

ifeq ($(WAVEFORM),fst)
VERILATOR_FLAGS += --trace-fst
else ifeq ($(WAVEFORM),vcd)
VERILATOR_FLAGS += --trace
else
$(error Unknown WAVEFORM '$(WAVEFORM)', use fst or vcd)
endif

VERILATOR_SIM_FLAGS  = +verilator+error+limit+10
VERILATOR_SIM_FLAGS += +verilator+rand+reset+2 +verilator+seed+$(SEED)
VERILATOR_SIM_FLAGS += +wave=$(TOP).$(WAVEFORM)

# Working dirs
VERILATOR_BUILDDIR := $(TARGET_DIR)/work_verilator
VERILATOR_SIMDIR   := $(TARGET_DIR)/sim_verilator

VERILATOR_BENDER := -t rtl -t test

.PHONY: verilator run-verilator gtkwave clean-verilator

$(VERILATOR_BUILDDIR) $(VERILATOR_SIMDIR):
	mkdir -p $@

# Regenerated whenever the source list changes
$(VERILATOR_BUILDDIR)/compile.f: $(TARGET_DIR)/../Bender.yml | $(VERILATOR_BUILDDIR)
	$(BENDER) script verilator $(VERILATOR_BENDER) > $@

verilator: $(VERILATOR_BUILDDIR)/compile.f | $(VERILATOR_SIMDIR)
	cd $(VERILATOR_BUILDDIR) && verilator $(VERILATOR_FLAGS) -f compile.f -o $(VERILATOR_SIMDIR)/$(TOP).verilator 2>&1 | tee compile.log

run-verilator: | $(VERILATOR_SIMDIR)
	cd $(VERILATOR_SIMDIR) && ./$(TOP).verilator $(VERILATOR_SIM_FLAGS) 2>&1 | tee $(TOP).log

gtkwave:
	cd $(VERILATOR_SIMDIR) && gtkwave $(TOP).$(WAVEFORM) &

clean-verilator:
	rm -rf $(VERILATOR_BUILDDIR) $(VERILATOR_SIMDIR)
