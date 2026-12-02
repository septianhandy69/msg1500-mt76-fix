#!/usr/bin/env bash
# Build the patched mt7615 kmod on Google Cloud Shell (x86_64 Debian).
# Usage:  bash cloudshell-build.sh
set -euo pipefail

REL=25.12.6
SDK_FILE="openwrt-sdk-${REL}-ramips-mt7621_gcc-14.3.0_musl.Linux-x86_64.tar.zst"
SDK_URL="https://downloads.openwrt.org/releases/${REL}/targets/ramips/mt7621/${SDK_FILE}"
CONF_URL="https://downloads.openwrt.org/releases/${REL}/targets/ramips/mt7621/config.buildinfo"

WORK="$HOME/msg1500-build"
OUT="$HOME/msg1500-kmod"
PATCH_B64='ZGlmZiAtLWdpdCBhL210NzYxNS9lZXByb20uYyBiL210NzYxNS9lZXByb20uYwppbmRleCBkNjgyOGUxLi5lNTU0NTZmIDEwMDY0NAotLS0gYS9tdDc2MTUvZWVwcm9tLmMKKysrIGIvbXQ3NjE1L2VlcHJvbS5jCkBAIC0yMDQsMTUgKzIwNCw2IEBAIGludCBtdDc2MTVfZWVwcm9tX2dldF90YXJnZXRfcG93ZXJfaW5kZXgoc3RydWN0IG10NzYxNV9kZXYgKmRldiwKIAlpZiAoY2hhaW5faWR4ID4gMykKIAkJcmV0dXJuIC1FSU5WQUw7CiAKLQkvKiBUU1NJIGRpc2FibGVkICovCi0JaWYgKG10NzYxNV9leHRfcGFfZW5hYmxlZChkZXYsIGNoYW4tPmJhbmQpKSB7Ci0JCWlmIChjaGFuLT5iYW5kID09IE5MODAyMTFfQkFORF8yR0haKQotCQkJcmV0dXJuIE1UX0VFX0VYVF9QQV8yR19UQVJHRVRfUE9XRVI7Ci0JCWVsc2UKLQkJCXJldHVybiBNVF9FRV9FWFRfUEFfNUdfVEFSR0VUX1BPV0VSOwotCX0KLQotCS8qIFRTU0kgZW5hYmxlZCAqLwogCWlmIChjaGFuLT5iYW5kID09IE5MODAyMTFfQkFORF8yR0haKSB7CiAJCWluZGV4ID0gTVRfRUVfVFgwXzJHX1RBUkdFVF9QT1dFUiArIGNoYWluX2lkeCAqIDY7CiAJfSBlbHNlIHsKZGlmZiAtLWdpdCBhL210NzYxNS9pbml0LmMgYi9tdDc2MTUvaW5pdC5jCmluZGV4IGU0MzdlMDguLmQ0NmY0ZmEgMTAwNjQ0Ci0tLSBhL210NzYxNS9pbml0LmMKKysrIGIvbXQ3NjE1L2luaXQuYwpAQCAtMjg0LDcgKzI4NCw3IEBAIHZvaWQgbXQ3NjE1X2luaXRfdHhwb3dlcihzdHJ1Y3QgbXQ3NjE1X2RldiAqZGV2LAogCSAgICAoTVRfRUVfUkFURV9QT1dFUl9FTiB8IE1UX0VFX1JBVEVfUE9XRVJfU0lHTikpCiAJCWRlbHRhICs9IHJhdGVfdmFsICYgTVRfRUVfUkFURV9QT1dFUl9NQVNLOwogCi0JaWYgKCFpc19tdDc2NjMoJmRldi0+bXQ3NikgJiYgbXQ3NjE1X2V4dF9wYV9lbmFibGVkKGRldiwgYmFuZCkpCisJaWYgKCFpc19tdDc2NjMoJmRldi0+bXQ3NikgJiYgIW10NzYxNV9leHRfcGFfZW5hYmxlZChkZXYsIGJhbmQpKQogCQl0YXJnZXRfY2hhaW5zID0gMTsKIAllbHNlCiAJCXRhcmdldF9jaGFpbnMgPSBuX2NoYWluczsK'

say() { printf '\n=== %s ===\n' "$*"; }

[ "$(uname -m)" = "x86_64" ] || { echo "ERROR: Cloud Shell harus x86_64"; exit 1; }

say "install host deps"
sudo apt-get update -qq
sudo apt-get install -y -qq build-essential clang flex bison g++ gawk \
  gcc-multilib g++-multilib gettext libncurses-dev libssl-dev python3 \
  rsync unzip zlib1g-dev file wget zstd cpio bc libelf-dev >/dev/null

mkdir -p "$WORK" "$OUT"
cd "$WORK"
df -h "$WORK" | tail -1

if [ ! -f "$SDK_FILE" ]; then
  say "download SDK (~time)"
  wget -q --show-progress -O "$SDK_FILE" "$SDK_URL"
fi

if [ ! -d sdk ]; then
  say "extract SDK"
  mkdir -p sdk
  tar --zstd -xf "$SDK_FILE" -C sdk --strip-components=1
fi
cd sdk

say "locate mt76 package"
MT76_MAKEFILE="$(find package -type f -path '*/kernel/mt76/Makefile' 2>/dev/null | head -n1 || true)"
if [ -z "$MT76_MAKEFILE" ]; then
  echo "mt76 not in core tree, updating feeds (may take a while)"
  ./scripts/feeds update -a
  ./scripts/feeds install -a
  MT76_MAKEFILE="$(find package feeds -type f -path '*/kernel/mt76/Makefile' 2>/dev/null | head -n1 || true)"
fi
[ -n "$MT76_MAKEFILE" ] || { echo "ERROR: mt76 Makefile not found"; exit 1; }
MT76_DIR="$(dirname "$MT76_MAKEFILE")"
echo "mt76: $MT76_DIR"

say "apply patch + bump PKG_RELEASE"
mkdir -p "$MT76_DIR/patches"
printf '%s' "$PATCH_B64" | base64 -d > "$MT76_DIR/patches/0202-wifi-mt76-mt7615-fix-extpa-txpower.patch"
sed -i '/^PKG_RELEASE:=/s/:=.*/:=4/' "$MT76_MAKEFILE"
grep -E '^PKG_(RELEASE|SOURCE_VERSION)' "$MT76_MAKEFILE"

say "seed .config"
if wget -q -O "$WORK/config.buildinfo" "$CONF_URL"; then
  cp "$WORK/config.buildinfo" .config
  sed -i 's/^CONFIG_TARGET_ALL_PROFILES=y/# CONFIG_TARGET_ALL_PROFILES is not set/' .config
  sed -i '/^CONFIG_TARGET_DEVICE_ramips_mt7621_DEVICE_/d' .config
  sed -i '/^CONFIG_TARGET_DEVICE_PACKAGES_/d' .config
else
  echo "config.buildinfo download failed, using minimal seed"
  : > .config
  printf '%s\n' \
    'CONFIG_TARGET_ramips=y' \
    'CONFIG_TARGET_ramips_mt7621=y' \
    'CONFIG_TARGET_MULTI_PROFILE=y' > .config
fi
cat >> .config <<'EOF'
CONFIG_TARGET_DEVICE_ramips_mt7621_DEVICE_raisecom_msg1500-x-00=y
CONFIG_PACKAGE_kmod-mt7615e=y
CONFIG_PACKAGE_kmod-mt7615-common=y
CONFIG_PACKAGE_kmod-mt7615-firmware=y
EOF

seed_minimal() {
  printf '%s\n' \
    'CONFIG_TARGET_ramips=y' \
    'CONFIG_TARGET_ramips_mt7621=y' \
    'CONFIG_TARGET_MULTI_PROFILE=y' \
    'CONFIG_TARGET_DEVICE_ramips_mt7621_DEVICE_raisecom_msg1500-x-00=y' \
    'CONFIG_PACKAGE_kmod-mt7615e=y' \
    'CONFIG_PACKAGE_kmod-mt7615-common=y' \
    'CONFIG_PACKAGE_kmod-mt7615-firmware=y' > .config
}

if ! make defconfig >/dev/null 2>&1; then
  echo "defconfig failed with buildinfo seed, retrying minimal seed"
  seed_minimal
  make defconfig >/dev/null
fi
grep -E 'CONFIG_TARGET_(MULTI_PROFILE|DEVICE_ramips_mt7621_DEVICE_raisecom)|CONFIG_PACKAGE_kmod-(mt7615|mt76)' .config || true

MAC80211_DIR="$(find package -type f -path '*/kernel/mac80211/Makefile' | head -n1 | xargs -r dirname)"

say "build mac80211 + mt76 (targeted)"
if ! make -j"$(nproc)" "$MAC80211_DIR/compile" V=s || ! make -j"$(nproc)" "$MT76_DIR/compile" V=s; then
  echo "targeted build failed, falling back to full 'make'"
  make -j"$(nproc)" V=s
fi

say "collect apk"
mkdir -p "$OUT"
find bin -type f \( -name 'kmod-mt7615-common-*.apk' -o -name 'kmod-mt7615e-*.apk' \
  -o -name 'kmod-mt76-core-*.apk' -o -name 'kmod-mt76-connac-*.apk' \) -exec cp -v {} "$OUT/" \;
COMMON="$(ls "$OUT"/kmod-mt7615-common-*.apk 2>/dev/null | head -n1 || true)"
if [ -n "$COMMON" ]; then
  cp -f "$COMMON" "$OUT/kmod-mt7615-common.apk"
fi

say "DONE"
ls -l "$OUT"
sha256sum "$OUT"/*.apk 2>/dev/null || true

APK_URL=""
if [ -n "$COMMON" ] && command -v curl >/dev/null 2>&1; then
  say "upload apk ke host publik (opsional)"
  APK_URL="$(curl -fsS -F 'reqtype=fileupload' -F "fileToUpload=@$COMMON" \
    https://catbox.moe/user/api.php 2>/dev/null || true)"
fi

echo
echo "=== CARA AMBIL APK ==="
if [ -n "$APK_URL" ]; then
  echo "URL langsung (bisa dipakai 'wget' di router):"
  echo "  $APK_URL"
  echo
  echo "Di router:"
  echo "  wget -O /tmp/kmod-mt7615-common.apk $APK_URL"
fi
echo
echo "Atau download ke HP lewat menu Cloud Shell (titik tiga > Download file), path:"
echo "  $COMMON"
echo
echo "Atau dari terminal Cloud Shell:"
echo "  cloudshell download $COMMON"
