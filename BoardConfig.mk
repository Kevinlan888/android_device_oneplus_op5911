#
# Copyright (C) 2026 The LineageOS Project
# SPDX-License-Identifier: Apache-2.0
#
# OnePlus Ace (PGZ110 / OP5911), MediaTek Dimensity 8100 (MT6895)
#
# Stage 2 layout:
#   - built here:        system, system_ext, product, vendor, odm,
#                        vendor_dlkm, odm_dlkm
#   - left untouched on device: boot, vendor_boot (stock recovery + fastbootd),
#     dtbo, my_* (ColorOS stock fstab still requires them)
#
# vendor/odm are assembled from the stock blobs under
# vendor/oneplus/op5911/proprietary; the VINTF manifest is generated from the
# stock vendor/odm manifests and raised to target-level 7.
#

DEVICE_PATH := device/oneplus/op5911

BUILD_BROKEN_DUP_RULES := true
BUILD_BROKEN_ELF_PREBUILT_PRODUCT_COPY_FILES := true

# The stock OPlus vendor labels ro.oplus.backlight.* / ro.oplus.bl.* for
# mtk_hal_pq. Those names are not vendor-prefixed, so Android 17's
# check_prop_prefix rejects them at build time. Keep the legacy labels for
# the stock PQ HAL and opt out of the build-time VTS namespace check.
BUILD_BROKEN_VENDOR_PROPERTY_NAMESPACE := true

# Architecture
TARGET_ARCH := arm64
TARGET_ARCH_VARIANT := armv8-2a-dotprod
TARGET_CPU_ABI := arm64-v8a
TARGET_CPU_VARIANT := generic
TARGET_CPU_VARIANT_RUNTIME := cortex-a55

TARGET_2ND_ARCH := arm
TARGET_2ND_ARCH_VARIANT := armv8-2a
TARGET_2ND_CPU_ABI := armeabi-v7a
TARGET_2ND_CPU_ABI2 := armeabi
TARGET_2ND_CPU_VARIANT := generic
TARGET_2ND_CPU_VARIANT_RUNTIME := cortex-a55

# Platform
TARGET_BOARD_PLATFORM := mt6895
TARGET_BOOTLOADER_BOARD_NAME := mt6895
TARGET_NO_BOOTLOADER := true

# Kernel / boot images: stage 2 still keeps the stock boot + vendor_boot on the
# device. The stock kernel is GKI 5.10.226; vendor_dlkm/odm_dlkm modules must
# match that vermagic. Switch to a prebuilt kernel later, after vendor boots.
TARGET_NO_KERNEL := true
BOARD_USES_RECOVERY_AS_BOOT := false
BOARD_BOOT_HEADER_VERSION := 4

# Recovery (stage 2): we build the AOSP recovery root here and graft it into the stock
# vendor_boot ramdisk's /system via vendor_boot-patch/. Recovery is the ONLY user of the
# vendor ramdisk's /system: normal boot runs the static first-stage /init from the stock
# boot.img generic ramdisk (loaded last, so it wins) and only reads the stock first_stage
# fstab + /lib/modules from the vendor ramdisk, never its /system. So replacing /system
# with AOSP recovery cannot affect normal boot. The stock OPPO recovery is AOSP recovery
# wrapped by phoenix_recovery, whose UI exposes no adb sideload; a clean AOSP recovery does.
TARGET_NO_RECOVERY := false
TARGET_RECOVERY_FSTAB := $(DEVICE_PATH)/recovery/recovery.fstab
TARGET_RECOVERY_PIXEL_FORMAT := RGBX_8888
BOARD_RECOVERYIMAGE_PARTITION_SIZE := 100663296

# A/B
AB_OTA_UPDATER := true
AB_OTA_PARTITIONS := \
    system \
    system_ext \
    product \
    vendor \
    odm \
    vendor_dlkm \
    odm_dlkm

# Partitions
BOARD_FLASH_BLOCK_SIZE := 262144
BOARD_BOOTIMAGE_PARTITION_SIZE := 67108864
BOARD_VENDOR_BOOTIMAGE_PARTITION_SIZE := 67108864
BOARD_DTBOIMG_PARTITION_SIZE := 8388608

# Super: 12348030976 bytes, single group "main" (same as stock lpdump).
# The stock layout also holds ten my_* partitions that this build does not
# produce, so NEVER flash super_empty.img / `fastboot flashall`.
BOARD_SUPER_PARTITION_SIZE := 12348030976
BOARD_SUPER_PARTITION_GROUPS := main
BOARD_MAIN_SIZE := 12343836672
BOARD_MAIN_PARTITION_LIST := \
    system \
    system_ext \
    product \
    vendor \
    odm \
    vendor_dlkm \
    odm_dlkm

# Debug bring-up: use ext4 (no shared blocks, 32MB headroom) for direct loop-mount editing
BOARD_SYSTEMIMAGE_FILE_SYSTEM_TYPE := ext4
BOARD_SYSTEM_EXTIMAGE_FILE_SYSTEM_TYPE := ext4
BOARD_PRODUCTIMAGE_FILE_SYSTEM_TYPE := ext4
BOARD_VENDORIMAGE_FILE_SYSTEM_TYPE := ext4
BOARD_EXT4_SHARE_DUP_BLOCKS := false
BOARD_SYSTEMIMAGE_PARTITION_RESERVED_SIZE := 33554432
BOARD_SYSTEM_EXTIMAGE_PARTITION_RESERVED_SIZE := 33554432
BOARD_PRODUCTIMAGE_PARTITION_RESERVED_SIZE := 33554432
BOARD_VENDORIMAGE_PARTITION_RESERVED_SIZE := 33554432
BOARD_ODMIMAGE_PARTITION_RESERVED_SIZE := 33554432

TARGET_COPY_OUT_SYSTEM_EXT := system_ext
TARGET_COPY_OUT_PRODUCT := product
TARGET_COPY_OUT_VENDOR := vendor
TARGET_COPY_OUT_ODM := odm
TARGET_COPY_OUT_VENDOR_DLKM := vendor_dlkm
TARGET_COPY_OUT_ODM_DLKM := odm_dlkm

# odm / vendor_dlkm / odm_dlkm are built from stock blobs in stage 2.
BOARD_ODMIMAGE_FILE_SYSTEM_TYPE := ext4
BOARD_VENDOR_DLKMIMAGE_FILE_SYSTEM_TYPE := ext4
BOARD_ODM_DLKMIMAGE_FILE_SYSTEM_TYPE := ext4

BOARD_USES_MTK_HARDWARE := true
BOARD_VNDK_VERSION := current

# Creates /metadata in the system root. first-stage init mounts it and
# switch_root must move it there, or init aborts right after mounting /system.
BOARD_USES_METADATA_PARTITION := true

TARGET_USERIMAGES_USE_F2FS := true
TARGET_USERIMAGES_USE_EXT4 := true

# AVB: stock vbmeta_b is flashed with --disable-verity --disable-verification,
# odm and my_* stay signed with the OPLUS key, so this build does not sign anything.
BOARD_AVB_ENABLE := false

# Properties
TARGET_SYSTEM_PROP += $(DEVICE_PATH)/system.prop
TARGET_SYSTEM_EXT_PROP += $(DEVICE_PATH)/system_ext.prop
TARGET_VENDOR_PROP += $(DEVICE_PATH)/vendor.prop
TARGET_ODM_PROP += $(DEVICE_PATH)/odm.prop

# Android 17 platform patch; the stock vendor blob patch level is older.
VENDOR_SECURITY_PATCH := 2026-12-01

# VINTF: install the stock-format vendor manifest + matrix as prebuilt files.
#
# Android 17's assemble_vintf is stricter than the runtime libvintf: the stock
# OP5911 manifest has both <interface> and <fqname> for HIDL HALs, and
# android.hardware.radio carries @1.2 and @1.6 fqnames under one <version>.
# Stock Android 15 accepts that at runtime, but assemble_vintf rejects it.
# Keep the stock format and copy the files into /vendor/etc/vintf instead of
# feeding them through DEVICE_MANIFEST_FILE / DEVICE_MATRIX_FILE.
#
# The files are installed by PRODUCT_COPY_FILES in device.mk.

# Camera: allow OplusCamera reserved format override.
# The camera HAL's select() uses a boolean key, so this must be a bool variable
# on Android 17 (a plain soong_config_set string is no longer accepted).
$(call soong_config_set_bool,camera,override_format_from_reserved,true)

# SELinux: the vendor-side rules (IMS props, init mounton) live in
# vendor-patch/vendor_sepolicy_append.cil, moved to sepolicy/vendor.
# Service names used by the system-side MtkIms app are labelled here.
include device/mediatek/sepolicy_vndr/SEPolicy.mk

BOARD_VENDOR_SEPOLICY_DIRS += \
    $(DEVICE_PATH)/sepolicy/vendor
SYSTEM_EXT_PRIVATE_SEPOLICY_DIRS += \
    $(DEVICE_PATH)/sepolicy/private
SYSTEM_EXT_PUBLIC_SEPOLICY_DIRS += \
    $(DEVICE_PATH)/sepolicy/public

SELINUX_IGNORE_NEVERALLOWS := true

-include vendor/oneplus/op5911/BoardConfigVendor.mk
