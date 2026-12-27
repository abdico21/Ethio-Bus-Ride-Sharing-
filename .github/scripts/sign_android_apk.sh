#!/usr/bin/env bash
set -euo pipefail
set +x
apk_path="${1:?Usage: sign_android_apk.sh path/to/app-release.apk}"
: "${ANDROID_KEYSTORE_BASE64:?Missing Actions secret ANDROID_KEYSTORE_BASE64}"
: "${ANDROID_KEYSTORE_PASSWORD:?Missing Actions secret ANDROID_KEYSTORE_PASSWORD}"
: "${ANDROID_KEY_ALIAS:?Missing Actions secret ANDROID_KEY_ALIAS}"
: "${ANDROID_KEY_PASSWORD:?Missing Actions secret ANDROID_KEY_PASSWORD}"
EXPECTED_CERT_SHA256="4470bd7de073b64485eae05403b0c84a16d4575f6c6d3d5e4f45448428efca40"
if [[ ! -f "$apk_path" ]]; then
  echo "::error::Unsigned APK not found: $apk_path"
  exit 1
fi
sdk_root="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
if [[ -z "$sdk_root" || ! -d "$sdk_root/build-tools" ]]; then
  echo "::error::Android SDK build-tools directory was not found."
  exit 1
fi
apksigner="$(python3 - "$sdk_root/build-tools" <<'PY'
import pathlib
import sys

root = pathlib.Path(sys.argv[1])
candidates = [path for path in root.glob("*/apksigner") if path.is_file()]
def version(path):
    return tuple(int(part) if part.isdigit() else part for part in path.parent.name.split("."))
print(max(candidates, key=version) if candidates else "")
PY
)"
if [[ -z "$apksigner" ]]; then
  echo "::error::apksigner is not installed in Android SDK build-tools."
  exit 1
fi
tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT
keystore="$tmp_dir/staging-upload.keystore"
clean_b64="$(printf '%s' "$ANDROID_KEYSTORE_BASE64" | tr -d '[:space:]')"
encoded_length=${#clean_b64}
echo "::notice::Staging keystore Base64 length after whitespace removal: ${encoded_length}; remainder modulo 4: $((encoded_length % 4))."
if [[ ! "$clean_b64" =~ ^[A-Za-z0-9+/]*={0,2}$ ]]; then
  echo "::error::ANDROID_KEYSTORE_BASE64 contains non-Base64 characters. Recreate it directly from the staging keystore file."
  exit 1
fi
if (( ${#clean_b64} == 0 || ${#clean_b64} % 4 != 0 )); then
  echo "::error::ANDROID_KEYSTORE_BASE64 is empty or truncated (invalid encoded length)."
  exit 1
fi
echo "::notice::Checkpoint: validating Base64 syntax and decoding staging keystore."
if [[ "$(uname -s)" == "Darwin" ]]; then
  decode_flag="-D"
else
  decode_flag="--decode"
fi
if ! printf '%s' "$clean_b64" | base64 "$decode_flag" > "$keystore" 2>"$tmp_dir/base64-error.txt"; then
  echo "::error::ANDROID_KEYSTORE_BASE64 could not be decoded."
  sed -n '1,4p' "$tmp_dir/base64-error.txt"
  exit 1
fi
if [[ ! -s "$keystore" ]]; then
  echo "::error::Decoded staging keystore is empty."
  exit 1
fi
echo "::notice::Checkpoint: keystore decoded; checking file signature."
magic="$(od -An -N4 -tx1 "$keystore" | tr -d '[:space:]')"
case "$magic" in
  feedfeed) ks_type="JKS" ;;
  *) ks_type="PKCS12" ;;
esac
echo "::notice::Detected keystore container type: $ks_type"
if ! command -v keytool >/dev/null 2>&1; then
  echo "::error::Java keytool is not available on this runner."
  exit 1
fi
echo "::notice::Checkpoint: checking configured alias and store password with keytool."
keytool_check="$(keytool -list -keystore "$keystore" -storetype "$ks_type" -storepass:env ANDROID_KEYSTORE_PASSWORD -alias "$ANDROID_KEY_ALIAS" 2>&1)" || {
  # Alias may have been rotated; attempt auto-discovery from keystore entries
  discovered_alias="$(keytool -list -v -keystore "$keystore" -storetype "$ks_type" \
    -storepass:env ANDROID_KEYSTORE_PASSWORD 2>/dev/null \
    | grep -i '^Alias name:' | head -n 1 | sed 's/^[Aa]lias [Nn]ame:[[:space:]]*//')" || true
  if [[ -n "$discovered_alias" ]] && keytool -list -keystore "$keystore" -storetype "$ks_type" \
    -storepass:env ANDROID_KEYSTORE_PASSWORD -alias "$discovered_alias" >/dev/null 2>&1; then
    echo "::notice::Configured alias not found; auto-discovered alias from keystore. Certificate fingerprint will confirm signing identity."
    ANDROID_KEY_ALIAS="$discovered_alias"
  else
    echo "::error::Staging keystore validation failed. Safe keytool diagnostic follows:"
    printf '%s\\n' "$keytool_check" | head -n 8
    exit 1
  fi
}
echo "::notice::Keystore alias and store password validation passed."
signed_path="${apk_path%.apk}-signed.apk"
echo "::notice::Checkpoint: signing APK with the validated staging keystore."
if sign_output="$("$apksigner" sign \
  --ks "$keystore" \
  --ks-type "$ks_type" \
  --ks-key-alias "$ANDROID_KEY_ALIAS" \
  --ks-pass env:ANDROID_KEYSTORE_PASSWORD \
  --key-pass env:ANDROID_KEY_PASSWORD \
  --out "$signed_path" \
  "$apk_path" 2>&1)"; then
  [[ -z "$sign_output" ]] || printf '%s\\n' "$sign_output"
  echo "::notice::APK signing command completed."
else
  sign_status=$?
  echo "::error::apksigner failed with exit code $sign_status. Safe diagnostic:"
  printf '%s\\n' "$sign_output" | head -n 20
  exit "$sign_status"
fi
echo "::notice::Checkpoint: verifying signed APK certificate."
if verify_output="$("$apksigner" verify --verbose --print-certs "$signed_path" 2>&1)"; then
  :
else
  verify_status=$?
  echo "::error::apksigner verification failed with exit code $verify_status. Safe diagnostic:"
  printf '%s\\n' "$verify_output" | head -n 20
  exit "$verify_status"
fi
echo "::notice::Safe apksigner certificate verification output follows:"
printf '%s\n' "$verify_output" | head -n 12
actual_cert="$(printf '%s\n' "$verify_output" | sed -nE 's/.*certificate SHA-256 digest:[[:space:]]*([[:xdigit:]:]+).*/\1/ip' | head -n 1 | tr '[:upper:]' '[:lower:]' | tr -d ':[:space:]' || true)"
echo "::notice::Staging APK signer certificate SHA-256: ${actual_cert:-unparsed}"
echo "::notice::Expected staging certificate SHA-256: ${EXPECTED_CERT_SHA256}"
if [[ -z "$actual_cert" ]]; then
  echo "::error::Could not parse the signer certificate fingerprint from apksigner output."
  exit 1
fi
if [[ "$actual_cert" != "$EXPECTED_CERT_SHA256" ]]; then
  echo "::error::Staging APK certificate fingerprint does not match the approved staging signing identity."
  exit 1
fi
echo "Staging APK signature verified; certificate fingerprint matches the approved staging identity."
echo "Signed APK: $signed_path"
