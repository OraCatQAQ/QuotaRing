#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source tools-env.sh
# Gradle never receives the signing password. The unsigned release is signed here.
key="${QR_KEYSTORE:-}"
password="${QR_STORE_PASS:-}"
unset QR_STORE_PASS
(cd android && ./gradlew :app:assembleRelease --console=plain)
apk="android/app/build/outputs/apk/release/app-release-unsigned.apk"
tool="$ANDROID_HOME/build-tools/36.0.0/apksigner"
dest="dist/QuotaRing-Android.apk"
if [ -z "$key" ]; then
  # Personal builds have a separate, explicit filename.
  dest="dist/QuotaRing-Local.apk"
  key="$HOME/.android/debug.keystore"
  if [ ! -s "$key" ]; then (cd android && ./gradlew :app:assembleDebug --console=plain); fi
  password=android
  aliasName=androiddebugkey
else
  aliasName="${QR_KEY_ALIAS:-quotaring}"
  : "${password:?Set QR_STORE_PASS for release signing}"
fi
QR_STORE_PASS="$password" "$tool" sign --ks "$key" --ks-key-alias "$aliasName" --ks-pass env:QR_STORE_PASS --debuggable-apk-permitted false --out "$dest" "$apk"
"$tool" verify "$dest"
echo "Verified $dest"
# Optional one-time private build for Android 9+ installs using the local preview key.
if [ "${QR_MIGRATE:-0}" = 1 ] && [ "$dest" = "dist/QuotaRing-Android.apk" ]; then
  lineage=".build/preview-to-release.lineage"
  old=(--ks "$HOME/.android/debug.keystore" --ks-key-alias androiddebugkey --ks-pass pass:android)
  new=(--ks "$key" --ks-key-alias "$aliasName" --ks-pass env:QR_STORE_PASS)
  QR_STORE_PASS="$password" "$tool" rotate --out "$lineage" --old-signer "${old[@]}" --new-signer "${new[@]}"
  localAPK=dist/QuotaRing-Upgrade.apk
  QR_STORE_PASS="$password" "$tool" sign --lineage "$lineage" --rotation-min-sdk-version 28 "${old[@]}" --next-signer "${new[@]}" --out "$localAPK" "$apk"
  "$tool" verify "$localAPK"
fi
