#!/bin/bash
# Build a patched vendor.img from the stock OP5911 vendor image.
#
# Run from the root of the LineageOS source tree after `source build/envsetup.sh`
# and `m fsck.erofs mkfs.erofs`:
#
#   device/oneplus/op5911/vendor-patch/patch-vendor-image.sh /path/to/stock/vendor.img
#
# Output: vendor/oneplus/op5911/images/vendor.img (picked up by BOARD_PREBUILT_VENDORIMAGE)
#
# Changes applied to the stock vendor:
#   - audio policy: drop "Voice Call In" so APM uses legacy call routing
#     (fixes audioserver abort / silent calls on Android 15)
#   - task_profiles.json: SFMainPolicy / SFRenderEnginePolicy -> foreground cpuset
#   - patched oplus fingerprint HAL in /vendor/bin/hw + fps_hal override
#   - powerscntbl.xml with launch/interaction boosts (bind-mounted over /odm)
#   - vendor sepolicy: radio may set MTK IMS props, init may mount on vendor_configs_file
#   - vendor_property_contexts: label ro.oplus.backlight./ro.oplus.bl. for mtk_hal_pq (log spam)
set -euo pipefail

STOCK=${1:?usage: $0 stock-vendor.img}
HERE=$(cd "$(dirname "$0")" && pwd)
TOP=${ANDROID_BUILD_TOP:-$(pwd)}
HOSTBIN=$TOP/out/host/linux-x86/bin
OUT=$TOP/vendor/oneplus/op5911/images/vendor.img
mkdir -p "$TOP/out"
WORK=$(mktemp -d "$TOP/out/op5911-vendor.XXXXXX")   # not /tmp: extraction needs ~2 GB
trap 'rm -rf "$WORK"' EXIT

for t in fsck.erofs mkfs.erofs; do
    [ -x "$HOSTBIN/$t" ] || { echo "missing $HOSTBIN/$t - run: m fsck.erofs mkfs.erofs" >&2; exit 1; }
done

echo "== extracting $STOCK"
"$HOSTBIN/fsck.erofs" --extract="$WORK/vendor" "$STOCK"

V=$WORK/vendor
F=$HERE/files
FSCFG=$WORK/fs_config
# mkfs.erofs looks up the image root as "" -> needs a "/" entry (the rest are "vendor/...")
{ echo "/ 0 2000 755"; cat "$HERE/vendor_fs_config.txt"; } > "$FSCFG"

install_file() {  # src dst-relative-to-vendor mode uid gid
    install -D -m "$3" "$1" "$V/$2"
    grep -q "^vendor/$2 " "$FSCFG" || echo "vendor/$2 $4 $5 $3" >> "$FSCFG"
}

echo "== applying patches"
install_file "$F/etc/audio_policy_configuration.xml"                    etc/audio_policy_configuration.xml 644 0 0
install_file "$F/etc/audio_policy_configuration_a2dp_offload_disabled.xml" etc/audio_policy_configuration_a2dp_offload_disabled.xml 644 0 0
install_file "$F/etc/task_profiles.json"                                etc/task_profiles.json 644 0 0
install_file "$F/etc/op5911/powerscntbl.xml"                            etc/op5911/powerscntbl.xml 644 0 0
install_file "$F/etc/op5911/oplus_camera_config"                        etc/op5911/oplus_camera_config 644 0 0
install_file "$F/etc/init/init.op5911.vendor.rc"                        etc/init/init.op5911.vendor.rc 644 0 0
install_file "$F/bin/hw/vendor.oplus.hardware.biometrics.fingerprint@2.1-service" \
             bin/hw/vendor.oplus.hardware.biometrics.fingerprint@2.1-service 755 0 2000
install_file "$F/usr/keylayout/touchpanel.kl"                          usr/keylayout/touchpanel.kl 644 0 0
grep -q '^vendor/etc/op5911 ' "$FSCFG" || echo "vendor/etc/op5911 0 2000 755" >> "$FSCFG"
# mkfs.erofs needs a canned fs_config entry for every intermediate dir of a new file.
grep -q '^vendor/usr ' "$FSCFG" || echo "vendor/usr 0 0 755" >> "$FSCFG"
grep -q '^vendor/usr/keylayout ' "$FSCFG" || echo "vendor/usr/keylayout 0 0 755" >> "$FSCFG"

if ! grep -q 'OP5911: allow MTK IMS' "$V/etc/selinux/vendor_sepolicy.cil"; then
    cat "$HERE/vendor_sepolicy_append.cil" >> "$V/etc/selinux/vendor_sepolicy.cil"
fi
if ! grep -q '^ro.oplus.backlight\. ' "$V/etc/selinux/vendor_property_contexts"; then
    cat "$HERE/vendor_property_contexts_append" >> "$V/etc/selinux/vendor_property_contexts"
fi
# Android 15 SurfaceFlinger with non-threaded RenderEngine defers present() past
# the lifetime of the screenshot RenderArea and crashes on every capture.
grep -q '^debug.renderengine.backend=skiagl$' "$V/build.prop"
sed -i 's/^debug.renderengine.backend=skiagl$/debug.renderengine.backend=skiaglthreaded/' "$V/build.prop"

# Drop the ColorOS-only app partitions (my_stock 3.8G, my_preload 1.4G,
# my_bigball 0.3G) - AOSP never reads them, and keeping them makes a full A/B OTA
# (which must carry every dynamic partition the fstab requires) too big for super.
# Must match the first-stage fstab edit in vendor_boot-patch/build-recovery.sh.
grep -qE '^my_stock ' "$V/etc/fstab.mt6895"
sed -i -E '/^(\/mnt\/vendor\/)?my_(stock|preload|bigball)[ \t]/d' "$V/etc/fstab.mt6895"
! grep -qE 'my_(stock|preload|bigball)' "$V/etc/fstab.mt6895"

echo "== repacking"
mkdir -p "$(dirname "$OUT")"
# vendor_file_contexts only has vendor-specific rules. The generic ones
# (/vendor(/.*)? -> vendor_file, /vendor/etc -> vendor_configs_file, ...) live in
# plat_file_contexts; without them most files get no label and init fails early.
PLAT_FC=$TOP/out/target/product/op5911/system/etc/selinux/plat_file_contexts
[ -f "$PLAT_FC" ] || { echo "missing $PLAT_FC - build systemimage first" >&2; exit 1; }
FC=$WORK/file_contexts
{ grep -E '^/(\(([a-z_/]+\|)*vendor(\|[a-z_/]+)*\)|vendor/)' "$PLAT_FC"
  cat "$V/etc/selinux/vendor_file_contexts"; } > "$FC"
# Pin both timestamp (-T0) and UUID (-U) so unchanged vendor repacks produce
# byte-identical images and incremental OTAs don't carry spurious vendor diffs.
"$HOSTBIN/mkfs.erofs" -zlz4hc,12 -T0 -U 59110000-0000-4000-8000-000000000001 \
    --mount-point=/vendor \
    --fs-config-file="$FSCFG" \
    --file-contexts="$FC" \
    "$OUT" "$V"

"$HOSTBIN/fsck.erofs" "$OUT" >/dev/null
ls -l "$OUT"
echo "done: $OUT"
