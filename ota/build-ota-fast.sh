#!/bin/bash
# Fast daily OP5911 OTA build: refresh target-files and package a Virtual A/B
# partial OTA containing ONLY system, system_ext, product (default).
#
# Keeps build-ota.sh for full releases / first-time installs. Use this script
# for day-to-day ROM development once both A and B slots on the phone already
# have the matching stock firmware and dynamic partitions from a full OTA.
#
# usage: device/oneplus/op5911/ota/build-ota-fast.sh [options]
#   --build-number VALUE        use VALUE instead of a timestamp
#   --incremental-from FILE     also build a partial incremental OTA from
#                               target_files-*.zip (full or fast)
#   --with-vendor               also repack and include patched vendor.img
#   --with-recovery             also build/graft and include vendor_boot.img
#   --skip-build                skip `m target-files-package` (re-package existing staging)
#   -h, --help                  show this help
#
# Output and logs go to OP5911_OTA_OUT from ota/local.env. Builds only; never flashes.
set -eo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
DEV=$(dirname "$HERE")
TOP=$(cd "$DEV/../../.." && pwd)
PRODUCT_OUT=$TOP/out/target/product/op5911
HOST_BIN=$TOP/out/host/linux-x86/bin
PRODUCT=${OP5911_PRODUCT:-lineage_op5911}
RELEASE=${OP5911_RELEASE:-bp1a}
VARIANT=${OP5911_VARIANT:-userdebug}
D=$PRODUCT_OUT/obj/PACKAGING/target_files_intermediates/${PRODUCT}-target_files
RAMDISK_REL=out/target/product/op5911/ramdisk-recovery.img

usage() {
    cat <<'EOF'
usage: device/oneplus/op5911/ota/build-ota-fast.sh [options]
  --build-number VALUE        use VALUE instead of a timestamp
  --incremental-from FILE     also build a partial incremental OTA from
                              target_files-*.zip (full or fast)
  --no-boot                   skip stock boot.img (keep target slot boot untouched)
  --with-vendor               also repack and include patched vendor.img
  --with-recovery             also build/graft and include vendor_boot.img
  --skip-build                skip `m target-files-package` (re-package existing staging)
  -h, --help                  show this help

Builds a fast Virtual A/B partial OTA (system, system_ext, product, boot by default).
Use build-ota.sh for full OTAs / first-time installs / user releases.
EOF
}

die() {
    printf '\nERROR: %s\n' "$*" >&2
    [ -n "${LOG:-}" ] && printf 'Build log: %s\n' "$LOG" >&2
    exit 1
}

REQ_BUILD_NUMBER=
INCR_FROM=
WITH_BOOT=1
WITH_VENDOR=0
WITH_RECOVERY=0
SKIP_BUILD=0
while [ $# -gt 0 ]; do
    case $1 in
        --build-number)
            [ $# -ge 2 ] || die "--build-number needs a value"
            REQ_BUILD_NUMBER=$2
            shift 2
            ;;
        --incremental-from)
            [ $# -ge 2 ] || die "--incremental-from needs a target-files zip"
            INCR_FROM=$(readlink -f "$2" 2>/dev/null) \
                || die "cannot resolve incremental source: $2"
            [ -f "$INCR_FROM" ] || die "incremental source not found: $2"
            shift 2
            ;;
        --no-boot)
            WITH_BOOT=0
            shift
            ;;
        --with-vendor)
            WITH_VENDOR=1
            shift
            ;;
        --with-recovery)
            WITH_RECOVERY=1
            shift
            ;;
        --skip-build)
            SKIP_BUILD=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            die "unknown argument: $1 (use --help)"
            ;;
    esac
done

[ -f "$HERE/local.env" ] || die "missing $HERE/local.env"
. "$HERE/local.env"
[ -n "${OP5911_OTA_OUT:-}" ] || die "OP5911_OTA_OUT not set in $HERE/local.env"

if [ "$SKIP_BUILD" -eq 1 ] && [ -z "$REQ_BUILD_NUMBER" ] && [ -f "$D/SYSTEM/build.prop" ]; then
    BUILD_NUMBER=$(grep -m1 '^ro\.build\.version\.incremental=' "$D/SYSTEM/build.prop" | cut -d= -f2-)
else
    BUILD_NUMBER=${REQ_BUILD_NUMBER:-${OP5911_BUILD_NUMBER:-$(date +%Y%m%d%H%M%S)}}
fi
case $BUILD_NUMBER in
    ''|eng.*|*[!A-Za-z0-9._-]*) die "invalid build number: $BUILD_NUMBER" ;;
esac
export BUILD_NUMBER

mkdir -p "$OP5911_OTA_OUT"
LOG=$OP5911_OTA_OUT/build-fast-$BUILD_NUMBER.log
: > "$LOG"

PARTIAL_DESC="system system_ext product"
[ "$WITH_BOOT" -eq 1 ] && PARTIAL_DESC="$PARTIAL_DESC boot"
[ "$WITH_VENDOR" -eq 1 ] && PARTIAL_DESC="$PARTIAL_DESC vendor"
[ "$WITH_RECOVERY" -eq 1 ] && PARTIAL_DESC="$PARTIAL_DESC vendor_boot"

printf '============================================================\n'
printf 'OP5911 fast partial OTA build\n'
printf '  BUILD_NUMBER: %s\n' "$BUILD_NUMBER"
printf '  partitions:   %s\n' "$PARTIAL_DESC"
printf '  source:       %s\n' "$TOP"
printf '  output:       %s\n' "$OP5911_OTA_OUT"
printf '  log:          %s\n' "$LOG"
[ -n "$INCR_FROM" ] && printf '  incremental:  %s\n' "$INCR_FROM"
[ "$SKIP_BUILD" -eq 1 ] && printf '  mode:         --skip-build (re-packaging staging)\n'
printf '============================================================\n'

cd "$TOP"
source build/envsetup.sh || die "build/envsetup.sh failed"
lunch ${PRODUCT}-${RELEASE}-${VARIANT} || die "lunch ${PRODUCT}-${RELEASE}-${VARIANT} failed"
export ANDROID_BUILD_TOP=$TOP

run_m() {
    m "$@" 2>&1 | tee -a "$LOG"
    return "${PIPESTATUS[0]}"
}

printf '\n=== [1/3] check host tools\n'
NEED_HOST_TOOLS=0
for bin in fsck.erofs mkfs.erofs ota_from_target_files add_img_to_target_files; do
    if [ ! -x "$HOST_BIN/$bin" ]; then
        NEED_HOST_TOOLS=1
        break
    fi
done
if [ "$NEED_HOST_TOOLS" -eq 1 ]; then
    printf '   missing host tools, building fsck.erofs mkfs.erofs otatools...\n'
    if ! run_m fsck.erofs mkfs.erofs otatools BUILD_NUMBER="$BUILD_NUMBER"; then
        die "host-tool build failed"
    fi
else
    printf '   host tools already present, skipping\n'
fi

if [ "$SKIP_BUILD" -eq 0 ]; then
    printf '\n=== [2/3] refresh target-files (known vendor_boot error is expected)\n'
    if ! run_m target-files-package BUILD_NUMBER="$BUILD_NUMBER"; then
        if ! grep -qF -- '--vendor_boot not compatible with given header version' "$LOG"; then
            die "target-files-package failed for an unexpected reason"
        fi
        [ -d "$D/META" ] || die "target-files staging was not populated"
        printf '\n   expected vendor_boot packaging error; staging is ready\n'
    fi

    [ -f "$D/SYSTEM/build.prop" ] || die "missing $D/SYSTEM/build.prop"
    grep -qxF "ro.build.version.incremental=$BUILD_NUMBER" "$D/SYSTEM/build.prop" \
        || die "staging tree is stale (build.prop does not contain $BUILD_NUMBER)"

    BUILT_APK=$PRODUCT_OUT/product/overlay/FrameworksResOverlayOP5911.apk
    STAGED_APK=$D/PRODUCT/overlay/FrameworksResOverlayOP5911.apk
    [ -f "$BUILT_APK" ] || die "missing built overlay: $BUILT_APK"
    [ -f "$STAGED_APK" ] || die "missing staged overlay: $STAGED_APK"
    BUILT_SHA=$(sha256sum "$BUILT_APK" | cut -d' ' -f1)
    STAGED_SHA=$(sha256sum "$STAGED_APK" | cut -d' ' -f1)
    [ "$BUILT_SHA" = "$STAGED_SHA" ] \
        || die "staged FrameworksResOverlayOP5911.apk does not match PRODUCT_OUT"
    printf '   overlay sha256: %s\n' "$STAGED_SHA"

    if [ "$WITH_RECOVERY" -eq 1 ]; then
        printf '\n=== [2b/3] build recovery prerequisites (--with-recovery)\n'
        if ! run_m android.hardware.boot-service.default_recovery "$RAMDISK_REL" \
                BUILD_NUMBER="$BUILD_NUMBER"; then
            die "recovery prerequisite build failed"
        fi
        [ -s "$TOP/$RAMDISK_REL" ] || die "missing $TOP/$RAMDISK_REL"
    fi
else
    printf '\n=== [2/3] --skip-build: using existing staging at %s\n' "$D"
    [ -f "$D/SYSTEM/build.prop" ] || die "missing $D/SYSTEM/build.prop"
fi

printf '\n=== [3/3] package fast partial OTA\n'
ota_args=()
[ "$WITH_BOOT" -eq 0 ] && ota_args+=(--no-boot)
[ "$WITH_VENDOR" -eq 1 ] && ota_args+=(--with-vendor)
[ "$WITH_RECOVERY" -eq 1 ] && ota_args+=(--with-recovery)
[ -n "$INCR_FROM" ] && ota_args+=(--incremental-from "$INCR_FROM")
if ! "$HERE/make-ota-fast.sh" "${ota_args[@]}" 2>&1 | tee -a "$LOG"; then
    die "fast OTA packaging failed"
fi

FAST_OTA=$OP5911_OTA_OUT/op5911-ota-fast-$BUILD_NUMBER.zip
TARGET_FILES=$OP5911_OTA_OUT/target_files-fast-$BUILD_NUMBER.zip
[ -f "$FAST_OTA" ] || die "fast OTA was not created: $FAST_OTA"
[ -f "$TARGET_FILES" ] || die "fast target-files archive was not created: $TARGET_FILES"

INCR=
if [ -n "$INCR_FROM" ]; then
    OLD=$(basename "$INCR_FROM" .zip)
    OLD=${OLD#target_files-fast-}
    OLD=${OLD#target_files-}
    INCR=$OP5911_OTA_OUT/op5911-ota-fast-incr-$OLD-to-$BUILD_NUMBER.zip
    [ -f "$INCR" ] || die "incremental fast OTA was not created: $INCR"
fi

printf '\n============================================================\n'
printf 'BUILD_DONE (fast partial OTA)\n'
printf '  BUILD_NUMBER: %s\n' "$BUILD_NUMBER"
printf '  partitions:   %s\n' "$PARTIAL_DESC"
printf '  fast OTA:     %s (%s)\n' "$FAST_OTA" "$(du -h "$FAST_OTA" | cut -f1)"
if [ -n "$INCR" ]; then
    printf '  incremental:  %s (%s)\n' "$INCR" "$(du -h "$INCR" | cut -f1)"
fi
printf '  target-files: %s (keep it for the next incremental)\n' "$TARGET_FILES"
printf '  log:          %s\n' "$LOG"
printf '============================================================\n'
