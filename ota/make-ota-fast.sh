#!/bin/bash
# Build a fast, sideloadable partial A/B OTA for OP5911 from an already-built
# target-files staging directory. Runs host tools only - no soong analysis.
#
# By default packages ONLY the 3 source-built partitions + stock boot:
#   system, system_ext, product, boot  (~2.64 GB instead of ~5.8 GB / 37 partitions)
#
# Skips the 33 unchanged partitions (17 MTK firmware, dtbo/vbmeta*,
# 10 stock dynamic partitions odm/my_*/dlkm, plus vendor & vendor_boot unless
# requested). Uses `ota_from_target_files --partial` (Virtual A/B) so untouched
# dynamic partitions in super are preserved on the target slot.
#
# Prerequisite:
#   - Both A and B slots on the phone have already been flashed with a full OTA
#     from build-ota.sh (same stock firmware + dynamic partition layout).
#   - Staging tree $D is populated (`m target-files-package`).
#   - If --with-recovery is used: recovery prerequisites are built.
#
# usage: device/oneplus/op5911/ota/make-ota-fast.sh [options]
#   --no-boot                   skip stock boot.img (keep target slot boot untouched)
#   --with-vendor               also repack and include patched vendor.img
#   --with-recovery             also graft and include recovery vendor_boot.img
#   --incremental-from FILE     also build a partial incremental OTA from
#                               target_files-*.zip (full or fast)
#   -h, --help                  show this help
#
# Output ($OP5911_OTA_OUT):
#   op5911-ota-fast-<tag>.zip                  partial OTA (sideload / update_engine_client)
#   op5911-ota-fast-incr-<old>-to-<tag>.zip    incremental partial OTA (with --incremental-from)
#   target_files-fast-<tag>.zip                lightweight archive for next incremental
set -eo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
DEV=$(dirname "$HERE")
TOP=$(cd "$DEV/../../.." && pwd)

usage() {
    cat <<'EOF'
usage: device/oneplus/op5911/ota/make-ota-fast.sh [options]
  --no-boot                   skip stock boot.img (keep target slot boot untouched)
  --with-vendor               also repack and include patched vendor.img
  --with-recovery             also graft and include recovery vendor_boot.img
  --incremental-from FILE     also build a partial incremental OTA from
                              target_files-*.zip (full or fast)
  -h, --help                  show this help

Packages system, system_ext, product, boot by default (Virtual A/B --partial).
Output goes to OP5911_OTA_OUT from ota/local.env.
EOF
}

WITH_BOOT=1
WITH_VENDOR=0
WITH_RECOVERY=0
INCR_FROM=
while [ $# -gt 0 ]; do
    case $1 in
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
        --incremental-from)
            [ $# -ge 2 ] || { echo "--incremental-from needs a file" >&2; exit 2; }
            INCR_FROM=$(readlink -f "$2")
            [ -f "$INCR_FROM" ] || { echo "incremental source not found: $2" >&2; exit 1; }
            shift 2
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "unknown arg $1 (use --help)" >&2
            exit 2
            ;;
    esac
done

[ -f "$HERE/local.env" ] && . "$HERE/local.env"
[ -n "${OP5911_OTA_OUT:-}" ] || { echo "OP5911_OTA_OUT not set (ota/local.env)" >&2; exit 1; }
if [ "$WITH_BOOT" -eq 1 ]; then
    [ -n "${OP5911_STOCK_BOOT:-}" ] || { echo "OP5911_STOCK_BOOT not set (ota/local.env)" >&2; exit 1; }
fi
if [ "$WITH_VENDOR" -eq 1 ]; then
    [ -n "${OP5911_STOCK_IMAGES:-}" ] || { echo "OP5911_STOCK_IMAGES not set (ota/local.env)" >&2; exit 1; }
fi
if [ "$WITH_RECOVERY" -eq 1 ]; then
    for v in OP5911_STOCK_VENDOR_BOOT OP5911_STOCK_BOOT; do
        [ -n "${!v:-}" ] || { echo "$v not set (ota/local.env)" >&2; exit 1; }
    done
fi

PRODUCT=${OP5911_PRODUCT:-lineage_op5911}
RELEASE=${OP5911_RELEASE:-bp1a}
VARIANT=${OP5911_VARIANT:-userdebug}

cd "$TOP"
set +e; source build/envsetup.sh >/dev/null 2>&1; lunch ${PRODUCT}-${RELEASE}-${VARIANT} >/dev/null 2>&1; set -e
export ANDROID_BUILD_TOP=$TOP
export PATH="$ANDROID_HOST_OUT/bin:$PATH"

D=out/target/product/op5911/obj/PACKAGING/target_files_intermediates/${PRODUCT}-target_files
IM=vendor/oneplus/op5911/images
OUT=$OP5911_OTA_OUT
SPL=${OP5911_SPL:-2025-07-01}

PARTIAL_PARTS="system system_ext product"
[ "$WITH_BOOT" -eq 1 ] && PARTIAL_PARTS="$PARTIAL_PARTS boot"
[ "$WITH_VENDOR" -eq 1 ] && PARTIAL_PARTS="$PARTIAL_PARTS vendor"
[ "$WITH_RECOVERY" -eq 1 ] && PARTIAL_PARTS="$PARTIAL_PARTS vendor_boot"

[ -d "$D/META" ] || { echo "no target-files staging at $D - run: m target-files-package otatools" >&2; exit 1; }
mkdir -p "$OUT"

echo "   fast partial partitions: $PARTIAL_PARTS"

echo "=== [1/5] misc_info: no vendor_boot/recovery image build"
MI=$D/META/misc_info.txt
[ -f "$MI.orig" ] || cp "$MI" "$MI.orig"
cp "$MI.orig" "$MI"
sed -i '/^vendor_boot=true$/d; /^vendor_boot_size=/d; /^no_recovery=/d' "$MI"
echo "no_recovery=true" >> "$MI"

echo "=== [2/5] build.prop identity for this device's recovery checks"
for p in SYSTEM/build.prop SYSTEM_EXT/etc/build.prop PRODUCT/etc/build.prop ODM/etc/build.prop \
         ODM_DLKM/etc/build.prop VENDOR_DLKM/etc/build.prop SYSTEM/system_dlkm/etc/build.prop; do
    [ -f "$D/$p" ] || continue
    sed -i 's/test-keys/release-keys/g' "$D/$p"
    sed -i -E 's/^(ro\.product\.[a-z_]+\.device)=.*/\1=ossi/' "$D/$p"
done
sed -i -E "s/^ro\.build\.version\.security_patch=.*/ro.build.version.security_patch=$SPL/" "$D/SYSTEM/build.prop"
grep -E '^ro\.build\.(tags|version\.security_patch)=|^ro\.product\.system\.device=' "$D/SYSTEM/build.prop" | sed 's/^/   /'

prop() { grep -m1 "^$1=" "$2" | cut -d= -f2-; }
pprop() {
    local k=$1 f v
    for f in PRODUCT/etc/build.prop ODM/etc/build.prop VENDOR/build.prop SYSTEM_EXT/etc/build.prop SYSTEM/build.prop; do
        [ -f "$D/$f" ] || continue
        v=$(grep -m1 -E "^ro\.product\.[a-z_]+\.$k=" "$D/$f" | cut -d= -f2-)
        [ -n "$v" ] && { echo "$v"; return; }
    done
}
S=$D/SYSTEM/build.prop
INCR=$(prop ro.build.version.incremental "$S")
FP="$(pprop brand)/$(pprop name)/$(pprop device):$(prop ro.build.version.release_or_codename "$S")/$(prop ro.build.id "$S")/$INCR:$(prop ro.build.type "$S")/$(prop ro.build.tags "$S")"
for p in SYSTEM/build.prop SYSTEM_EXT/etc/build.prop PRODUCT/etc/build.prop ODM/etc/build.prop \
         ODM_DLKM/etc/build.prop VENDOR_DLKM/etc/build.prop SYSTEM/system_dlkm/etc/build.prop; do
    [ -f "$D/$p" ] || continue
    sed -i -E "s|^ro\.build\.fingerprint=.*|ro.build.fingerprint=$FP|" "$D/$p"
    sed -i -E "s|^ro\.build\.thumbprint=.*|ro.build.thumbprint=$FP|" "$D/$p"
done
echo "   packaging fingerprint: $FP"

echo "=== [3/5] (re)build system/system_ext/product images from the edited tree"
rm -f "$D"/IMAGES/{system,system_ext,product}.{img,map} "$D"/META/care_map.{pb,txt}
add_img_to_target_files -a "$D"

echo "=== [4/5] extra partitions (boot=${WITH_BOOT}, vendor=${WITH_VENDOR}, recovery=${WITH_RECOVERY})"
if [ "$WITH_BOOT" -eq 1 ]; then
    [ -f "$OP5911_STOCK_BOOT" ] || { echo "missing OP5911_STOCK_BOOT: $OP5911_STOCK_BOOT" >&2; exit 1; }
    cp -f "$OP5911_STOCK_BOOT" "$D/IMAGES/boot.img"
fi
if [ "$WITH_VENDOR" -eq 1 ]; then
    "$DEV/vendor-patch/patch-vendor-image.sh" "$OP5911_STOCK_IMAGES/vendor.img" | tail -1
    cp -f "$IM/vendor.img" "$D/IMAGES/vendor.img"
    # Partial OTAs require a version field (ro.vendor.build.date.utc) for every
    # included partition in target_files, otherwise update_engine rejects the manifest.
    mkdir -p "$D/VENDOR"
    printf 'ro.vendor.build.date.utc=%s\n' "$(prop ro.build.date.utc "$S")" > "$D/VENDOR/build.prop"
fi
if [ "$WITH_RECOVERY" -eq 1 ]; then
    PF=$OUT/recovery-build-$INCR.props
    {
        echo "ro.build.fingerprint=$FP"
        echo "ro.build.version.incremental=$INCR"
        echo "ro.build.date.utc=$(prop ro.build.date.utc "$S")"
        echo "ro.build.version.security_patch=$(prop ro.build.version.security_patch "$S")"
    } > "$PF"
    sed 's/^/   /' "$PF"
    RECOVERY_BUILD_PROPS=$PF "$DEV/vendor_boot-patch/build-recovery.sh" \
        "$OP5911_STOCK_VENDOR_BOOT" "$OP5911_STOCK_BOOT" | grep -E 'permissive|sanitized|vendor_boot-recovery.img'
    cp -f "$IM/vendor_boot-recovery.img" "$D/IMAGES/vendor_boot.img"

    # Safety: recovery in this vendor_boot must never auto-format
    W=$(mktemp -d "$TOP/out/op5911-ota-check.XXXXXX"); trap 'rm -rf "$W"' EXIT
    python3 system/tools/mkbootimg/unpack_bootimg.py --boot_img "$D/IMAGES/vendor_boot.img" --out "$W" >/dev/null
    lz4 -d -q "$W/vendor_ramdisk00" "$W/rd.cpio"
    ( cd "$W" && cpio -i --quiet --to-stdout system/etc/recovery.fstab < rd.cpio ) > "$W/recovery.fstab"
    if grep -vE '^\s*#' "$W/recovery.fstab" | grep -qE 'formattable|[[:space:]]/cache[[:space:]]'; then
        echo "recovery.fstab in vendor_boot still has formattable or /cache - refusing" >&2; exit 1
    fi
    ( cd "$W" && cpio -i --quiet --to-stdout prop.default < rd.cpio ) | grep -qxF "ro.build.fingerprint=$FP" \
        || { echo "recovery prop.default fingerprint != $FP" >&2; exit 1; }
    echo "   recovery safety check: ok"
fi

# Ensure every requested partial partition is listed in META/ab_partitions.txt
for p in $PARTIAL_PARTS; do
    grep -qx "$p" "$D/META/ab_partitions.txt" || echo "$p" >> "$D/META/ab_partitions.txt"
done

echo "=== [5/5] ota_from_target_files --partial"
mkdir -p "$OUT/tmp"; export TMPDIR=$OUT/tmp
TAG=$INCR
case $INCR in eng.*)
    TAG=$INCR-$(date +%m%d%H%M)
    echo "   WARNING: built without BUILD_NUMBER ($INCR): PackageManager may keep stale package cache." >&2
    ;;
esac
TF=$OUT/target_files-fast-$TAG.zip
[ "$(readlink -f "$TF")" != "$INCR_FROM" ] || { echo "refusing to overwrite --incremental-from $INCR_FROM" >&2; exit 1; }
rm -f "$TF"

PROPS=$(cd "$D" && ls -d SYSTEM/build.prop SYSTEM_EXT/etc/build.prop PRODUCT/etc/build.prop \
    VENDOR/build.prop ODM/etc/build.prop ODM_DLKM/etc/build.prop VENDOR_DLKM/etc/build.prop 2>/dev/null || true)
case " $(echo $PROPS) " in *" SYSTEM/build.prop "*) ;; *) echo "SYSTEM/build.prop missing" >&2; exit 1 ;; esac

# Only zip the images belonging to PARTIAL_PARTS (skip any leftover stock images in $D/IMAGES)
IMG_FILES=()
tot=0
for p in $PARTIAL_PARTS; do
    [ -f "$D/IMAGES/$p.img" ] || { echo "missing $D/IMAGES/$p.img" >&2; exit 1; }
    IMG_FILES+=("IMAGES/$p.img")
    tot=$((tot + $(stat -c %s "$D/IMAGES/$p.img")))
    [ -f "$D/IMAGES/$p.map" ] && IMG_FILES+=("IMAGES/$p.map")
done
echo "   zipping ${#IMG_FILES[@]} image/map files (~$((tot / 1048576)) MB) into $TF"
( cd "$D" && zip -q -0 -r "$TF" META OTA $PROPS "${IMG_FILES[@]}" )

FAST_OTA=$OUT/op5911-ota-fast-$TAG.zip
rm -f "$FAST_OTA"
ota_from_target_files --skip_compatibility_check --partial "$PARTIAL_PARTS" "$TF" "$FAST_OTA"

check_meta() {
    local z=$1 post
    post=$(unzip -p "$z" META-INF/com/android/metadata | sed -n 's/^post-build=//p')
    [ "$post" = "$FP" ] || { echo "post-build $post != expected fingerprint $FP" >&2; exit 1; }
    unzip -p "$z" META-INF/com/android/metadata | grep -E '^(ota-type|pre-device|pre-build|post-build|post-security-patch-level)=' | sed 's/^/   /'
    ls -la "$z"
}
check_meta "$FAST_OTA"

if [ -n "$INCR_FROM" ]; then
    OLD=$(basename "$INCR_FROM" .zip)
    OLD=${OLD#target_files-fast-}
    OLD=${OLD#target_files-}
    INC=$OUT/op5911-ota-fast-incr-$OLD-to-$TAG.zip
    rm -f "$INC"
    ota_from_target_files --skip_compatibility_check --partial "$PARTIAL_PARTS" -i "$INCR_FROM" "$TF" "$INC"
    check_meta "$INC"
fi

rm -rf "$OUT/tmp"
echo "=== DONE_OK  fast partial OTA ready (keep $TF for the next incremental)"
