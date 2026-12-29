#
# Copyright (C) 2026 The LineageOS Project
# SPDX-License-Identifier: Apache-2.0
#

DEVICE_PATH := device/oneplus/op5911

# Launched with Android 12 (vendor API 31), Virtual A/B with compression
PRODUCT_SHIPPING_API_LEVEL := 31
$(call inherit-product, $(SRC_TARGET_DIR)/product/virtual_ab_ota/launch_with_vendor_ramdisk.mk)

# The Android 12 vendor still links against VNDK v31
PRODUCT_EXTRA_VNDK_VERSIONS := 31

# Dynamic partitions (super image is NOT built: the device keeps odm/my_* etc.)
PRODUCT_USE_DYNAMIC_PARTITIONS := true
PRODUCT_BUILD_SUPER_PARTITION := false

# Recovery (stage 2): force BUILDING_RECOVERY_IMAGE even though TARGET_NO_KERNEL is set,
# so the recovery root/ramdisk rules exist. We only ever build the ramdisk target
# (recovery.img itself would need the kernel we don't build):
#   m out/target/product/op5911/ramdisk-recovery.img
# The root is then grafted into the stock vendor_boot ramdisk by vendor_boot-patch/.
# Do NOT run a full `m` with this on - it would try to build recovery.img and fail on the kernel.
PRODUCT_BUILD_RECOVERY_IMAGE := true

# Kernel is not part of this build (stage 2 still uses the stock boot/vendor_boot)
PRODUCT_OTA_ENFORCE_VINTF_KERNEL_REQUIREMENTS := false

PRODUCT_SOONG_NAMESPACES += $(DEVICE_PATH)

# A/B
AB_OTA_POSTINSTALL_CONFIG += \
    RUN_POSTINSTALL_system=true \
    POSTINSTALL_PATH_system=system/bin/otapreopt_script \
    FILESYSTEM_TYPE_system=erofs \
    POSTINSTALL_OPTIONAL_system=true

PRODUCT_PACKAGES += \
    bootctl \
    checkpoint_gc \
    fastbootd \
    otapreopt_script \
    update_engine \
    update_engine_client \
    update_engine_sideload \
    update_verifier

# Display
TARGET_SCREEN_DENSITY := 480
TARGET_SCREEN_HEIGHT := 2412
TARGET_SCREEN_WIDTH := 1080

# Overlays
PRODUCT_ENFORCE_RRO_TARGETS := *
PRODUCT_PACKAGES += \
    CarrierConfigOverlayOP5911 \
    FrameworksResOverlayOP5911 \
    SettingsOverlayOP5911 \
    SystemUIOverlayOP5911 \
    TelephonyOverlayOP5911 \
    WifiResOverlayOP5911

# Doze: oplus pickup sensor -> ambient display pulse
PRODUCT_PACKAGES += \
    OplusDoze

# Doze exemptions + default grants for the AOSP SMS and clock apps (see the xml comments)
PRODUCT_COPY_FILES += \
    $(DEVICE_PATH)/configs/sysconfig/op5911-power-whitelist.xml:$(TARGET_COPY_OUT_PRODUCT)/etc/sysconfig/op5911-power-whitelist.xml \
    $(DEVICE_PATH)/configs/default-permissions/default-permissions-op5911.xml:$(TARGET_COPY_OUT_PRODUCT)/etc/default-permissions/default-permissions-op5911.xml

# IMS (MediaTek, vendor/mediatek/ims)
# Inlined from vendor/mediatek/ims/ims.mk so we can keep persist.dbg.wfc_avail_ovr=0
# without triggering duplicate-sysprop errors in post_process_props (Android 17 removed
# PackageTagsList.includes(String), which ImsLocationHandler calls when WFC is enabled).
PRODUCT_SOONG_NAMESPACES += \
    vendor/mediatek/ims

PRODUCT_PACKAGES += \
    ImsService \
    mtk-ims \
    mtk-ims-telephony

PRODUCT_PRODUCT_PROPERTIES += \
    persist.dbg.volte_avail_ovr=1 \
    persist.dbg.vt_avail_ovr=1 \
    persist.dbg.wfc_avail_ovr=0 \
    persist.vendor.vilte_support=0 \
    persist.vendor.ims_support=1 \
    persist.vendor.volte_support=1

PRODUCT_COPY_FILES += \
    vendor/mediatek/ims/configs/permissions/privapp-permissions-com.mediatek.ims.xml:$(TARGET_COPY_OUT_SYSTEM)/etc/permissions/privapp-permissions-com.mediatek.ims.xml

# Fingerprint: stock declares this in my_product, which AOSP does not read.
# SystemServer only starts FingerprintService when the feature is present.
PRODUCT_COPY_FILES += \
    frameworks/native/data/etc/android.hardware.fingerprint.xml:$(TARGET_COPY_OUT_PRODUCT)/etc/permissions/android.hardware.fingerprint.xml \
    frameworks/native/data/etc/android.hardware.biometrics.face.xml:$(TARGET_COPY_OUT_PRODUCT)/etc/permissions/android.hardware.biometrics.face.xml

# ZRAM: stock swap_enable.sh skips swapon when hybridswap_enable is present
# (ColorOS uses its own hybridswap daemon), so enable 75% ZRAM from system_ext.
PRODUCT_COPY_FILES += \
    $(DEVICE_PATH)/configs/zram/fstab.zram:$(TARGET_COPY_OUT_SYSTEM_EXT)/etc/fstab.zram \
    $(DEVICE_PATH)/configs/zram/init.op5911.zram.rc:$(TARGET_COPY_OUT_SYSTEM_EXT)/etc/init/init.op5911.zram.rc

# Source-built vendor: use the patched mt6895 fstab (drops my_stock/my_preload/
# my_bigball, which this build does not produce).
PRODUCT_COPY_FILES += \
    $(DEVICE_PATH)/rootdir/etc/fstab.mt6895:$(TARGET_COPY_OUT_VENDOR)/etc/fstab.mt6895 \
    vendor/oneplus/op5911/proprietary/vendor/etc/fstab.emmc:$(TARGET_COPY_OUT_VENDOR)/etc/fstab.emmc \
    vendor/oneplus/op5911/proprietary/vendor/etc/fstab.enableswap:$(TARGET_COPY_OUT_VENDOR)/etc/fstab.enableswap

# VINTF: stock-format files copied in, not run through assemble_vintf.
# See the comment in BoardConfig.mk for why.
PRODUCT_COPY_FILES += \
    $(DEVICE_PATH)/vintf/manifest.xml:$(TARGET_COPY_OUT_VENDOR)/etc/vintf/manifest.xml \
    $(DEVICE_PATH)/vintf/compatibility_matrix.xml:$(TARGET_COPY_OUT_VENDOR)/etc/vintf/compatibility_matrix.xml

# vendor-patch extras that do not exist in the stock blob list (they were
# added after op5911-vendor.mk was generated).
PRODUCT_COPY_FILES += \
    vendor/oneplus/op5911/proprietary/vendor/bin/hw/vendor.oplus.hardware.biometrics.fingerprint@2.1-service:$(TARGET_COPY_OUT_VENDOR)/bin/hw/vendor.oplus.hardware.biometrics.fingerprint@2.1-service \
    vendor/oneplus/op5911/proprietary/vendor/etc/init/init.op5911.vendor.rc:$(TARGET_COPY_OUT_VENDOR)/etc/init/init.op5911.vendor.rc \
    vendor/oneplus/op5911/proprietary/vendor/etc/op5911/oplus_camera_config:$(TARGET_COPY_OUT_VENDOR)/etc/op5911/oplus_camera_config \
    vendor/oneplus/op5911/proprietary/vendor/etc/op5911/powerscntbl.xml:$(TARGET_COPY_OUT_VENDOR)/etc/op5911/powerscntbl.xml \
    vendor/oneplus/op5911/proprietary/vendor/usr/keylayout/touchpanel.kl:$(TARGET_COPY_OUT_VENDOR)/usr/keylayout/touchpanel.kl

# Log tags: silence MediaTek RIL/IMS chatter on user/userdebug
include $(DEVICE_PATH)/configs/vendor_logtag.mk

# Inherit the proprietary side (currently only the patched vendor image)
$(call inherit-product-if-exists, vendor/oneplus/op5911/op5911-vendor.mk)

# Stock OplusCamera + oplus-fwk stubs (for 64MP remosaic / APS pipeline)
$(call inherit-product, $(DEVICE_PATH)/oplus-fwk/oplus-fwk.mk)
$(call inherit-product, $(DEVICE_PATH)/opluscamera.mk)

# Optional GApps (MindTheGapps, see vendor/gapps/gapps-vendor.mk): skipped when
# vendor/gapps does not exist or when building with WITH_GAPPS=false.
ifneq ($(WITH_GAPPS),false)
$(call inherit-product-if-exists, vendor/gapps/gapps-vendor.mk)
endif

# Debug: pre-authorize this PC's adb key (userdebug only), so adb works on the
# first boot after the userdata wipe, even if SystemUI never comes up.
# Replace configs/adb_keys with your own ~/.android/adbkey.pub.
ifneq ($(TARGET_BUILD_VARIANT),user)
ifneq ($(wildcard $(DEVICE_PATH)/configs/adb_keys),)
PRODUCT_ADB_KEYS := $(DEVICE_PATH)/configs/adb_keys
endif
endif

# Stock ODM VINTF fragments (installed as files; runtime libvintf merges them).
PRODUCT_COPY_FILES += \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/manifest_dsds.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/manifest_dsds.xml \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/manifest_ss.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/manifest_ss.xml \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/telephony_manifest_dsds.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/telephony_manifest_dsds.xml \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/telephony_manifest_ssss.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/telephony_manifest_ssss.xml \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/manifest/android.hardware.power.stats-service.oplus.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/manifest/android.hardware.power.stats-service.oplus.xml \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/manifest/android.hardware.power.stats.IPowerStats.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/manifest/android.hardware.power.stats.IPowerStats.xml \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/manifest/device_manifest_communication_center_aidl.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/manifest/device_manifest_communication_center_aidl.xml \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/manifest/device_manifest_subsys.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/manifest/device_manifest_subsys.xml \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/manifest/manifest_engineer_aidl.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/manifest/manifest_engineer_aidl.xml \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/manifest/manifest_misc_aidl.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/manifest/manifest_misc_aidl.xml \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/manifest/manifest_nfc_sn100t.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/manifest/manifest_nfc_sn100t.xml \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/manifest/manifest_oplusSensor_aidl.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/manifest/manifest_oplusSensor_aidl.xml \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/manifest/manifest_oplus_bluetooth_audio_extend.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/manifest/manifest_oplus_bluetooth_audio_extend.xml \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/manifest/manifest_oplus_camera_rfi.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/manifest/manifest_oplus_camera_rfi.xml \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/manifest/manifest_oplus_cameraextension_aidl.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/manifest/manifest_oplus_cameraextension_aidl.xml \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/manifest/manifest_oplus_cammidasservice_aidl.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/manifest/manifest_oplus_cammidasservice_aidl.xml \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/manifest/manifest_oplus_charger_aidl.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/manifest/manifest_oplus_charger_aidl.xml \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/manifest/manifest_oplus_cryptoeng.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/manifest/manifest_oplus_cryptoeng.xml \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/manifest/manifest_oplus_displaypanelfeature.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/manifest/manifest_oplus_displaypanelfeature.xml \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/manifest/manifest_oplus_face.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/manifest/manifest_oplus_face.xml \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/manifest/manifest_oplus_felica.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/manifest/manifest_oplus_felica.xml \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/manifest/manifest_oplus_fido.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/manifest/manifest_oplus_fido.xml \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/manifest/manifest_oplus_fingerprint.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/manifest/manifest_oplus_fingerprint.xml \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/manifest/manifest_oplus_gameopt.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/manifest/manifest_oplus_gameopt.xml \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/manifest/manifest_oplus_ifaa.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/manifest/manifest_oplus_ifaa.xml \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/manifest/manifest_oplus_lmvibrator.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/manifest/manifest_oplus_lmvibrator.xml \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/manifest/manifest_oplus_nfcExtns.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/manifest/manifest_oplus_nfcExtns.xml \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/manifest/manifest_oplus_nfc_aidl.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/manifest/manifest_oplus_nfc_aidl.xml \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/manifest/manifest_oplus_riskdetect.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/manifest/manifest_oplus_riskdetect.xml \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/manifest/manifest_oplus_sendextcamcmd.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/manifest/manifest_oplus_sendextcamcmd.xml \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/manifest/manifest_oplus_stability_project_aidl.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/manifest/manifest_oplus_stability_project_aidl.xml \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/manifest/manifest_oplus_virtualdevice_audio.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/manifest/manifest_oplus_virtualdevice_audio.xml \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/manifest/manifest_oplus_virtualdevice_camera.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/manifest/manifest_oplus_virtualdevice_camera.xml \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/manifest/manifest_performance_aidl.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/manifest/manifest_performance_aidl.xml \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/manifest/manifest_powermonitor_aidl.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/manifest/manifest_powermonitor_aidl.xml \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/manifest/manifest_rpmh_aidl.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/manifest/manifest_rpmh_aidl.xml \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/manifest/manifest_secure_element.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/manifest/manifest_secure_element.xml \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/manifest/manifest_touch_aidl.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/manifest/manifest_touch_aidl.xml \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/manifest/manifest_transmessage.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/manifest/manifest_transmessage.xml \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/manifest/oplus_aidl_wifi_service_device_manifest.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/manifest/oplus_aidl_wifi_service_device_manifest.xml \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/manifest/ormsHalService-default.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/manifest/ormsHalService-default.xml \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/manifest/vendor.oplus.hardware.olc2_aidl.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/manifest/vendor.oplus.hardware.olc2_aidl.xml \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/manifest/vendor.oplus.hardware.urcc-service.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/manifest/vendor.oplus.hardware.urcc-service.xml \
    vendor/oneplus/op5911/proprietary/odm/etc/vintf/manifest/vibrator-default.xml:$(TARGET_COPY_OUT_ODM)/etc/vintf/manifest/vibrator-default.xml

# Stock VENDOR VINTF fragments (installed as files; runtime libvintf merges them).
PRODUCT_COPY_FILES += \
    vendor/oneplus/op5911/proprietary/vendor/etc/vintf/manifest/android.hardware.boot@1.2.xml:$(TARGET_COPY_OUT_VENDOR)/etc/vintf/manifest/android.hardware.boot@1.2.xml \
    vendor/oneplus/op5911/proprietary/vendor/etc/vintf/manifest/android.hardware.cas@1.2-service-lazy.xml:$(TARGET_COPY_OUT_VENDOR)/etc/vintf/manifest/android.hardware.cas@1.2-service-lazy.xml \
    vendor/oneplus/op5911/proprietary/vendor/etc/vintf/manifest/android.hardware.health@2.1.xml:$(TARGET_COPY_OUT_VENDOR)/etc/vintf/manifest/android.hardware.health@2.1.xml \
    vendor/oneplus/op5911/proprietary/vendor/etc/vintf/manifest/android.hardware.neuralnetworks-shim-service-mtk.xml:$(TARGET_COPY_OUT_VENDOR)/etc/vintf/manifest/android.hardware.neuralnetworks-shim-service-mtk.xml \
    vendor/oneplus/op5911/proprietary/vendor/etc/vintf/manifest/android.hardware.security.keymint-service.trustonic.xml:$(TARGET_COPY_OUT_VENDOR)/etc/vintf/manifest/android.hardware.security.keymint-service.trustonic.xml \
    vendor/oneplus/op5911/proprietary/vendor/etc/vintf/manifest/android.hardware.security.secureclock-service.trustonic.xml:$(TARGET_COPY_OUT_VENDOR)/etc/vintf/manifest/android.hardware.security.secureclock-service.trustonic.xml \
    vendor/oneplus/op5911/proprietary/vendor/etc/vintf/manifest/android.hardware.security.sharedsecret-service.trustonic.xml:$(TARGET_COPY_OUT_VENDOR)/etc/vintf/manifest/android.hardware.security.sharedsecret-service.trustonic.xml \
    vendor/oneplus/op5911/proprietary/vendor/etc/vintf/manifest/android.hardware.usb@1.2-service-mediatekv2.xml:$(TARGET_COPY_OUT_VENDOR)/etc/vintf/manifest/android.hardware.usb@1.2-service-mediatekv2.xml \
    vendor/oneplus/op5911/proprietary/vendor/etc/vintf/manifest/android.hardware.wifi.hostapd.xml:$(TARGET_COPY_OUT_VENDOR)/etc/vintf/manifest/android.hardware.wifi.hostapd.xml \
    vendor/oneplus/op5911/proprietary/vendor/etc/vintf/manifest/android.hardware.wifi.supplicant.xml:$(TARGET_COPY_OUT_VENDOR)/etc/vintf/manifest/android.hardware.wifi.supplicant.xml \
    vendor/oneplus/op5911/proprietary/vendor/etc/vintf/manifest/android.hardware.wifi@1.0-service.xml:$(TARGET_COPY_OUT_VENDOR)/etc/vintf/manifest/android.hardware.wifi@1.0-service.xml \
    vendor/oneplus/op5911/proprietary/vendor/etc/vintf/manifest/gnss-default.xml:$(TARGET_COPY_OUT_VENDOR)/etc/vintf/manifest/gnss-default.xml \
    vendor/oneplus/op5911/proprietary/vendor/etc/vintf/manifest/gnss@2.1-service.xml:$(TARGET_COPY_OUT_VENDOR)/etc/vintf/manifest/gnss@2.1-service.xml \
    vendor/oneplus/op5911/proprietary/vendor/etc/vintf/manifest/lbs_hidl_service@1.0.xml:$(TARGET_COPY_OUT_VENDOR)/etc/vintf/manifest/lbs_hidl_service@1.0.xml \
    vendor/oneplus/op5911/proprietary/vendor/etc/vintf/manifest/lights-mtk-default.xml:$(TARGET_COPY_OUT_VENDOR)/etc/vintf/manifest/lights-mtk-default.xml \
    vendor/oneplus/op5911/proprietary/vendor/etc/vintf/manifest/manifest_android.hardware.drm@1.4-service.clearkey.xml:$(TARGET_COPY_OUT_VENDOR)/etc/vintf/manifest/manifest_android.hardware.drm@1.4-service.clearkey.xml \
    vendor/oneplus/op5911/proprietary/vendor/etc/vintf/manifest/manifest_android.hardware.drm@1.4-service.widevine.xml:$(TARGET_COPY_OUT_VENDOR)/etc/vintf/manifest/manifest_android.hardware.drm@1.4-service.widevine.xml \
    vendor/oneplus/op5911/proprietary/vendor/etc/vintf/manifest/manifest_apuware_apusys.xml:$(TARGET_COPY_OUT_VENDOR)/etc/vintf/manifest/manifest_apuware_apusys.xml \
    vendor/oneplus/op5911/proprietary/vendor/etc/vintf/manifest/manifest_apuware_hmp.xml:$(TARGET_COPY_OUT_VENDOR)/etc/vintf/manifest/manifest_apuware_hmp.xml \
    vendor/oneplus/op5911/proprietary/vendor/etc/vintf/manifest/manifest_apuware_utils.xml:$(TARGET_COPY_OUT_VENDOR)/etc/vintf/manifest/manifest_apuware_utils.xml \
    vendor/oneplus/op5911/proprietary/vendor/etc/vintf/manifest/manifest_cameraprovider.xml:$(TARGET_COPY_OUT_VENDOR)/etc/vintf/manifest/manifest_cameraprovider.xml \
    vendor/oneplus/op5911/proprietary/vendor/etc/vintf/manifest/manifest_hwcomposer.xml:$(TARGET_COPY_OUT_VENDOR)/etc/vintf/manifest/manifest_hwcomposer.xml \
    vendor/oneplus/op5911/proprietary/vendor/etc/vintf/manifest/manifest_media_c2_V1_1_default.xml:$(TARGET_COPY_OUT_VENDOR)/etc/vintf/manifest/manifest_media_c2_V1_1_default.xml \
    vendor/oneplus/op5911/proprietary/vendor/etc/vintf/manifest/manifest_oplus_cwb.xml:$(TARGET_COPY_OUT_VENDOR)/etc/vintf/manifest/manifest_oplus_cwb.xml \
    vendor/oneplus/op5911/proprietary/vendor/etc/vintf/manifest/manifest_soter_aidl.xml:$(TARGET_COPY_OUT_VENDOR)/etc/vintf/manifest/manifest_soter_aidl.xml \
    vendor/oneplus/op5911/proprietary/vendor/etc/vintf/manifest/memtrack-mediatek.xml:$(TARGET_COPY_OUT_VENDOR)/etc/vintf/manifest/memtrack-mediatek.xml \
    vendor/oneplus/op5911/proprietary/vendor/etc/vintf/manifest/power-default.xml:$(TARGET_COPY_OUT_VENDOR)/etc/vintf/manifest/power-default.xml \
    vendor/oneplus/op5911/proprietary/vendor/etc/vintf/manifest/vendor.mediatek.hardware.neuropilot.agent@1.0-service.xml:$(TARGET_COPY_OUT_VENDOR)/etc/vintf/manifest/vendor.mediatek.hardware.neuropilot.agent@1.0-service.xml \
    vendor/oneplus/op5911/proprietary/vendor/etc/vintf/manifest/vendor.oplus.hardware.wifi.supplicant.xml:$(TARGET_COPY_OUT_VENDOR)/etc/vintf/manifest/vendor.oplus.hardware.wifi.supplicant.xml
