# SPDX-License-Identifier: Apache-2.0

ifndef RENOIR_KERNEL_RULES_INCLUDED
RENOIR_KERNEL_RULES_INCLUDED := true
renoir_work := $(abspath $(RENOIR_GKI_OUT))
renoir_clang := $(TARGET_KERNEL_CLANG_PATH)
renoir_kernel_tools := $(abspath prebuilts/kernel-build-tools/linux-x86/bin)
renoir_symbol_lists := $(shell ROOT_DIR=$(CURDIR); KERNEL_DIR=$(KERNEL_SRC); \
    . $(KERNEL_SRC)/build.config.gki.aarch64; \
    for list in $$KMI_SYMBOL_LIST $$ADDITIONAL_KMI_SYMBOL_LISTS; do echo $(KERNEL_SRC)/$$list; done)

$(RENOIR_GKI_OUT)/abi_symbollist.raw: $(renoir_symbol_lists) $(KERNEL_SRC)/build.config.gki.aarch64
	mkdir -p $(dir $@)
	awk 'NF == 1 && $$1 ~ /^[A-Za-z_][A-Za-z_0-9]*$$/ {print $$1}' $(renoir_symbol_lists) | LC_ALL=C sort -u > $@.tmp
	mv $@.tmp $@

$(TARGET_KERNEL_CONFIG_EXT): $(RENOIR_GKI_OUT)/abi_symbollist.raw $(RENOIR_GKI_LISTS)/build.mk
	printf '%s\n' CONFIG_TRIM_UNUSED_KSYMS=y CONFIG_MODULE_SIG_ALL=y \
	    'CONFIG_UNUSED_KSYMS_WHITELIST="$(abspath $<)"' > $@

$(TARGET_PREBUILT_INT_KERNEL): $(shell find $(RENOIR_GKI_MODULES)/qcom $(RENOIR_GKI_MODULES)/nxp \
    $(RENOIR_GKI_MODULES)/kernel $(RENOIR_GKI_MODULES)/drivers $(RENOIR_GKI_DT)/include -type f -o -type l) \
    $(wildcard kernel/xiaomi/sm8550/kernel/sched/walt/*.[ch] kernel/xiaomi/sm8550/drivers/soc/qcom/sps/*.[ch]) \
    kernel/xiaomi/sm8550/kernel/sched/walt/Makefile kernel/xiaomi/sm8550/drivers/soc/qcom/sps/Makefile \
    $(addprefix $(KERNEL_SRC)/drivers/mmc/host/,sdhci-msm.h cqhci-core.c cqhci-crypto.c cqhci.h) \
    $(RENOIR_GKI_LISTS)/first-stage $(RENOIR_GKI_LISTS)/late

include $(RENOIR_GKI_DT)/bootloader/layout.mk
renoir_dt_sources := $(shell find $(RENOIR_GKI_DT) -type f -o -type l)
renoir_dt_tools := $(HOST_OUT_EXECUTABLES)/dtc $(HOST_OUT_EXECUTABLES)/mkdtboimg $(renoir_kernel_tools)/ufdt_apply_overlay
renoir_dt_entries := $(renoir_dtb_entries) $(renoir_dtbo_entries)
renoir_legacy_dt_entries := $(filter-out shima.dtb renoir-board-overlay.dtbo,$(renoir_dt_entries))

$(RENOIR_GKI_OUT)/dtb.img: .KATI_IMPLICIT_OUTPUTS := $(BOARD_PREBUILT_DTBOIMAGE)
$(RENOIR_GKI_OUT)/dtb.img: $(renoir_dt_sources) $(renoir_dt_tools) $(RENOIR_GKI_LISTS)/build.mk
	mkdir -p $(renoir_work)/dt
	set -e; for entry in shima.dtb renoir-board-overlay.dtbo; do \
	    case "$$entry" in shima.dtb) source=renoir-shima.dts;; *) source=renoir-board-overlay.dts;; esac; \
	    LD_LIBRARY_PATH=$(renoir_clang)/lib64 $(renoir_clang)/bin/clang -E -P -nostdinc -undef -D__DTS__ -x assembler-with-cpp \
	        -I$(RENOIR_GKI_DT)/include -I$(RENOIR_GKI_DT)/platform -I$(RENOIR_GKI_DT) \
	        $(RENOIR_GKI_DT)/$$source -o $(renoir_work)/dt/$$entry.dts; \
	    $(HOST_OUT_EXECUTABLES)/dtc -q -@ -I dts -O dtb -o $(renoir_work)/dt/$$entry $(renoir_work)/dt/$$entry.dts; \
	done
	set -e; for entry in $(renoir_legacy_dt_entries); do \
	    LD_LIBRARY_PATH=$(renoir_clang)/lib64 $(renoir_clang)/bin/clang -E -nostdinc -undef -D__DTS__ -x assembler-with-cpp \
	        -I$(RENOIR_GKI_DT)/bootloader/legacy/include \
	        $(RENOIR_GKI_DT)/bootloader/legacy/qcom/$${entry%.*}.dts -o $(renoir_work)/dt/$$entry.dts; \
	    $(HOST_OUT_EXECUTABLES)/dtc -q -@ -I dts -O dtb -b 0 -i$(RENOIR_GKI_DT)/bootloader/legacy/qcom \
	        -o $(renoir_work)/dt/$$entry $(renoir_work)/dt/$$entry.dts; \
	done
	$(renoir_kernel_tools)/ufdt_apply_overlay $(renoir_work)/dt/shima.dtb $(renoir_work)/dt/renoir-board-overlay.dtbo $(renoir_work)/dt/merged-ufdt.dtb
	$(HOST_OUT_EXECUTABLES)/mkdtboimg create $(BOARD_PREBUILT_DTBOIMAGE).tmp --page_size=4096 --version=0 $(addprefix $(renoir_work)/dt/,$(renoir_dtbo_entries))
	cat $(addprefix $(renoir_work)/dt/,$(renoir_dtb_entries)) > $@.tmp
	mv $(BOARD_PREBUILT_DTBOIMAGE).tmp $(BOARD_PREBUILT_DTBOIMAGE)
	mv $@.tmp $@

$(PRODUCT_OUT)/dtb.img: $(RENOIR_GKI_OUT)/dtb.img
	cp $< $@
endif
