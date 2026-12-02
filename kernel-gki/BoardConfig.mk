# SPDX-License-Identifier: Apache-2.0

RENOIR_GKI_MODULES := kernel/xiaomi/renoir-modules
RENOIR_GKI_DT := kernel/xiaomi/renoir-devicetrees/qcom/renoir
RENOIR_GKI_OUT := $(PRODUCT_OUT)/obj/RENOIR_GKI
RENOIR_GKI_LISTS := $(DEVICE_PATH)/kernel-gki
RENOIR_GKI_FIRST := $(strip $(shell cat $(RENOIR_GKI_LISTS)/first-stage))
RENOIR_GKI_LATE := $(strip $(shell cat $(RENOIR_GKI_LISTS)/late))

TARGET_KERNEL_SOURCE := kernel/xiaomi/sm8550
TARGET_KERNEL_CONFIG := gki_defconfig
TARGET_KERNEL_CONFIG_EXT := $(RENOIR_GKI_OUT)/kmi.config
# Use the ROM toolchain for GKI; the common board pins Clang for the legacy kernel.
TARGET_KERNEL_CLANG_VERSION :=
TARGET_KERNEL_ADDITIONAL_FLAGS += BRANCH=android13-5.15 KMI_GENERATION=8 KCFLAGS=-D__ANDROID_COMMON_KERNEL__
# V4L2 UAPI references POSIX timespec in the C90 userspace header tests.
TARGET_KERNEL_ADDITIONAL_FLAGS += USERCFLAGS=-D_POSIX_C_SOURCE=200809L
# Export the UAPI headers required by Renoir userspace.
RENOIR_GKI_UAPI_DIRS := \
    qcom/opensource/renoir-audio \
    qcom/opensource/datarmnet/core \
    qcom/opensource/display-drivers \
    qcom/opensource/renoir-vidc \
    nxp/opensource/driver
TARGET_KERNEL_ADDITIONAL_FLAGS += ext-mod-dirs="$(addprefix ../$(notdir $(RENOIR_GKI_MODULES))/,$(RENOIR_GKI_UAPI_DIRS))"
TARGET_KERNEL_EXT_MODULE_ROOT := $(RENOIR_GKI_MODULES)
TARGET_KERNEL_EXT_MODULES := qcom/opensource
BOARD_CUSTOM_DTBIMG_MK := $(RENOIR_GKI_LISTS)/build.mk
BOARD_CUSTOM_DTBOIMG_MK := $(BOARD_CUSTOM_DTBIMG_MK)
BOARD_PREBUILT_DTBOIMAGE := $(RENOIR_GKI_OUT)/dtbo.img
BOOT_KERNEL_MODULES := $(RENOIR_GKI_FIRST)
BOARD_VENDOR_RAMDISK_KERNEL_MODULES_LOAD := $(RENOIR_GKI_FIRST)
BOARD_VENDOR_RAMDISK_RECOVERY_KERNEL_MODULES_LOAD := $(RENOIR_GKI_FIRST)
BOARD_VENDOR_RAMDISK_CHARGER_KERNEL_MODULES_LOAD := $(RENOIR_GKI_FIRST)
BOARD_VENDOR_KERNEL_MODULES_LOAD := $(RENOIR_GKI_FIRST) $(RENOIR_GKI_LATE)
BOARD_KERNEL_CMDLINE += firmware_class.path=/etc/firmware,/odm/firmware,/vendor/firmware,/firmware/image,/vendor/firmware_mnt/image
