#
# Copyright (C) 2021 The LineageOS Project
#
# SPDX-License-Identifier: Apache-2.0
#

PRODUCT_COPY_FILES += \
    device/xiaomi/renoir/configs/perf/targetresourceconfigs.xml:$(TARGET_COPY_OUT_VENDOR)/etc/perf/targetresourceconfigs.xml \
    device/xiaomi/renoir/configs/display/init.renoir-hdr.rc:$(TARGET_COPY_OUT_VENDOR)/etc/init/init.renoir-hdr.rc
PRODUCT_VENDOR_PROPERTIES += ro.vendor.display.renoir_hdr_hbm=true

# Prefer the Renoir panel profile over the generic Dolby profile.
PRODUCT_COPY_FILES += \
    device/xiaomi/renoir/configs/display/dolby_vision.cfg:$(TARGET_COPY_OUT_VENDOR)/etc/dolby_vision.cfg

# Inherit from sm8350-common
$(call inherit-product, device/xiaomi/sm8350-common/common.mk)

# Bluetooth
PRODUCT_PRODUCT_PROPERTIES += ro.bluetooth.leaudio_switcher.supported=true

# Inherit MiuiCamera Makefile
$(call inherit-product-if-exists, vendor/xiaomi/miuicamera-renoir/device.mk)

# Audio
$(call soong_config_set_bool,xiaomi_audio,lhdc_offload,true)
PRODUCT_COPY_FILES += \
    $(LOCAL_PATH)/audio/audio_platform_info_shimaidp.xml:$(TARGET_COPY_OUT_VENDOR)/etc/audio/sku_shima/audio_platform_info_shimaidp.xml \
    $(LOCAL_PATH)/audio/mixer_paths_shimaidp.xml:$(TARGET_COPY_OUT_VENDOR)/etc/audio/sku_shima/mixer_paths_shimaidp.xml \
    $(LOCAL_PATH)/audio/mixer_paths_overlay_dynamic.xml:$(TARGET_COPY_OUT_VENDOR)/etc/audio/sku_shima/mixer_paths_overlay_dynamic.xml \
    $(LOCAL_PATH)/audio/mixer_paths_overlay_static.xml:$(TARGET_COPY_OUT_VENDOR)/etc/audio/sku_shima/mixer_paths_overlay_static.xml \
    $(LOCAL_PATH)/audio/sound_trigger_mixer_paths_shimaidp.xml:$(TARGET_COPY_OUT_VENDOR)/etc/audio/sku_shima/sound_trigger_mixer_paths_shimaidp.xml \
    $(LOCAL_PATH)/audio/sound_trigger_platform_info.xml:$(TARGET_COPY_OUT_VENDOR)/etc/audio/sku_shima/sound_trigger_platform_info.xml

# Display
PRODUCT_COPY_FILES += \
    $(LOCAL_PATH)/configs/display/display_renoir.xml:$(TARGET_COPY_OUT_PRODUCT)/etc/displayconfig/display_id_4630946480857061762.xml \
    $(LOCAL_PATH)/configs/display/display_renoir.xml:$(TARGET_COPY_OUT_PRODUCT)/etc/displayconfig/display_id_4630946545580055170.xml

# Overlays
DEVICE_PACKAGE_OVERLAYS += \
    $(LOCAL_PATH)/overlay \
    $(LOCAL_PATH)/overlay-lineage

PRODUCT_PACKAGES += \
    NfcOverlayRenoir \
    RenoirRadioSettings \
    SettingsOverlayRenoir \
    SettingsOverlayGlobal \
    SettingsOverlayChina \
    SettingsOverlayJapan

# Soong namespaces
PRODUCT_SOONG_NAMESPACES += \
    $(LOCAL_PATH)

# Vibrator
$(call soong_config_set,qti_vibrator,effect_lib,libqtivibratoreffect.xiaomi)
$(call soong_config_set_bool,qti_vibrator,use_effect_stream,true)

PRODUCT_COPY_FILES += \
    vendor/xiaomi/renoir/proprietary/vendor/etc/vibrator/effect_0.bin:$(TARGET_COPY_OUT_VENDOR)/etc/vibrator/primitive_effect_1.bin \
    vendor/xiaomi/renoir/proprietary/vendor/etc/vibrator/effect_3.bin:$(TARGET_COPY_OUT_VENDOR)/etc/vibrator/primitive_effect_2.bin \
    $(foreach id,0 3 4 5 6 7 8,$(LOCAL_PATH)/configs/vibrator/primitive_effect_$(id).bin:$(TARGET_COPY_OUT_VENDOR)/etc/vibrator/primitive_effect_$(id).bin)

# WiFi
PRODUCT_PACKAGES += \
    TargetWifiOverlay

# Call the proprietary setup
$(call inherit-product, vendor/xiaomi/renoir/renoir-vendor.mk)

# Qualcomm BoostFramework
PRODUCT_BOOT_JARS_EXTRA += QPerformance UxPerformance
