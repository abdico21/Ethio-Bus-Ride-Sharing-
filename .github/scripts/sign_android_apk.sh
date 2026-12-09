#!/usr/bin/env bash
set -euo pipefail
set +x

apk_path="${1:?Usage: sign_android_apk.sh path/to/app-release.apk}"
: "${ANDROID_KEYSTORE_BASE64:?Missing Actions secret ANDROID_KEYSTORE_BASE64}"
: "${ANDROID_KEYSTORE_PASSWORD:?Missing Actions secret ANDROID_KEYSTORE_PASSWORD}"
: "${ANDROID_KEY_ALIAS:?Missing Actions secret ANDROID_KEY_ALIAS}"
: "${ANDROID_KEY_PASSWORD:?Missing Actions secret ANDROID_KEY_PASSWORD}"

if [[ ! -f "$apk_path" ]]; then
  echo "::error::Unsigned APK not found: $apk_path"
  exit 1
fi

sdk_root="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
if [[ -z "$sdk_root" || ! -d "$sdk_root/build-tools" ]]; then
  echo "::error::Android SDK build-tools directory was not found on this runner."
  exit 1
fi

mapfile -t signers < <(find "$sdk_root/build-tools" -type f -name apksigner -print | sort -V)
if [[ ${#signers[@]} -eq 0 ]]; then
  echo "::error::apksigner is not installed in the Android SDK build-tools."
  exit 1
fi
apksigner="${signers[-1]}"

tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT
keystore="$tmp_dir/staging-upload.jks"

if ! printf '%s' "$ANDROID_KEYSTORE_BASE64" | base64 --decode > "$keystore"; then
  echo "::error::ANDROID_KEYSTORE_BASE64 is malformed. Re-encode the original JKS file as one Base64 value."
  exit 1
fi
if [[ ! -s "$keystore" ]]; then
  echo "::error::Decoded Android keystore is empty."
  exit 1
fi

if ! keytool -list -keystore "$keystore" -storepass "$ANDROID_KEYSTORE_PASSWORD" -alias "$ANDROID_KEY_ALIAS" >/dev/null 2>&1; then
  echo "::error::Keystore, store password, or key alias is invalid."
  exit 1
fi

signed_path="${apk_path%.apk}-signed.apk"
"$apksigner" sign \
  --ks "$keystore" \
  --ks-key-alias "$ANDROID_KEY_ALIAS" \
  --ks-pass env:ANDROID_KEYSTORE_PASSWORD \
  --key-pass env:ANDROID_KEY_PASSWORD \
  --out "$signed_path" \
  "$apk_path"

"$apksigner" verify --verbose --print-certs "$signed_path"
echo "Signed APK verified: $signed_path"
