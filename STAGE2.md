# Stage 2: source-built vendor

This branch converts the OP5911 tree from a prebuilt patched `vendor.img`
(stage 1) to a source-built vendor tree in the pys110/xaga style.

## What is built now

| Partition | Source |
|---|---|
| system, system_ext, product | device tree |
| vendor | `vendor/oneplus/op5911/proprietary/vendor` + generated `op5911-vendor.mk`/`Android.bp` |
| odm | `vendor/oneplus/op5911/proprietary/odm` |
| vendor_dlkm | `vendor/oneplus/op5911/proprietary/kernel_modules/vendor_dlkm` |
| odm_dlkm | built empty for now (stock has no modules) |
| boot, vendor_boot, dtbo | still stock on device |
| my_* | still stock on device; `my_stock/my_preload/my_bigball` are removed from fstab |

## Generated files

- `proprietary-files.txt`: 6676 stock blob paths (vendor + odm).
- `vendor/oneplus/op5911/op5911-vendor.mk`: `PRODUCT_COPY_FILES` + symlink `PRODUCT_PACKAGES`.
- `vendor/oneplus/op5911/Android.bp`: 798 `install_symlink` modules for the stock symlinks.
- `vendor/oneplus/op5911/BoardConfigVendor.mk`: 298 vendor_dlkm modules.
- `device/oneplus/op5911/vintf/manifest.xml`: merged stock vendor+odm manifests,
  raised from target-level 6 to 7.
- `device/oneplus/op5911/vintf/compatibility_matrix.xml`: stock device matrix
  (vendor-ndk 31 / system-sdk 31).
- `device/oneplus/op5911/vintf/device_framework_matrix.xml`: every stock HAL
  listed as optional.
- `device/oneplus/op5911/vendor.prop` / `odm.prop`: stock non-identity props.
- `device/oneplus/op5911/rootdir/etc/fstab.mt6895`: patched stock fstab.
- `device/oneplus/op5911/sepolicy/vendor`: the old stage-1 CIL/property contexts.

## Build

```bash
source build/envsetup.sh
lunch lineage_op5911-cp2a-userdebug
m vendorimage odmimage vendor_dlkmimage odm_dlkmimage
```

Start with vendor-only images; keep the stock boot/vendor_boot on the device.

## Before flashing

1. Validate VINTF against Android 17's level 7 matrix (`checkvintf`).
2. The stock vendor was target-level 6 / sepolicy 31.0. If checkvintf complains,
   fix the manifest/HAL versions before flashing.
3. `BOARD_AVB_ENABLE` is still `false`; flash `vbmeta_b` with
   `--disable-verity --disable-verification` as in stage 1.
4. Do **not** flash `super_empty.img` or run `fastboot flashall`: the super
   layout still contains the stock `my_*` partitions.
5. Reapply any `vendor-patch` fixes that are not covered by the generated tree
   (audio policy, task_profiles, fingerprint, powerscntbl, property contexts).
   The generator already drops the relevant files into `proprietary/vendor`,
   and `vendor.prop` sets `debug.renderengine.backend=skiaglthreaded`.

## Known gaps

- `sepolicy/private` and `sepolicy/public` are minimal; expect neverallow/denial
  fixes during bring-up.
- `target-level=7` is provisional. The stock HIDL composer is 2.1/2.3, which
  level 7 accepts; if you later need level 8, you need AIDL composer3.
- `my_*` partitions are not built. Keep them on the device or patch the fstab
  further if you want to drop them.
