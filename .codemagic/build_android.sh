#!/usr/bin/env bash
set -euo pipefail
set +x

APP_KIND="${1:?Usage: build_android.sh passenger|driver|operator|admin}"
APP_PATH="${2:?Missing app path}"
FLUTTER_PROJECT_NAME="${3:?Missing Flutter project name}"

if [[ "${CM_BRANCH:-}" != "staging" ]]; then
  echo "Refusing to build: this release workflow is staging-only (CM_BRANCH must be staging)." >&2
  exit 1
fi

: "${API_BASE_URL:?Missing staging API_BASE_URL}"
: "${SUPABASE_URL:?Missing staging SUPABASE_URL}"
: "${ETHIO_BUS_SUPABASE_ANON_KEY:?Missing ETHIO_BUS_SUPABASE_ANON_KEY}"
: "${ANDROID_KEYSTORE_BASE64:?Missing ANDROID_KEYSTORE_BASE64}"
: "${ANDROID_KEYSTORE_PASSWORD:?Missing ANDROID_KEYSTORE_PASSWORD}"
: "${ANDROID_KEY_ALIAS:?Missing ANDROID_KEY_ALIAS}"
: "${ANDROID_KEY_PASSWORD:?Missing ANDROID_KEY_PASSWORD}"

case "$APP_KIND" in
  passenger|driver|operator|admin) ;;
  *) echo "Unsupported app kind: $APP_KIND" >&2; exit 1 ;;
esac

test -f "$APP_PATH/pubspec.yaml"
flutter --version
java -version
flutter create --platforms=android --org et.ethiobus.staging --project-name "$FLUTTER_PROJECT_NAME" "$APP_PATH"

case "$APP_KIND" in
  passenger) python3 .github/scripts/patch_passenger_auth.py ;;
  operator) python3 .github/scripts/patch_operator_auth.py ;;
  driver|admin) echo "No app-specific auth patch required." ;;
esac

python3 .github/scripts/disable_android_release_lint.py "$APP_PATH/android/app"
(
  cd "$APP_PATH"
  flutter pub get
  flutter analyze --no-pub --no-fatal-infos
  flutter test --no-pub
  flutter build apk --release --build-number="${BUILD_NUMBER:-1}" \
    --dart-define=API_BASE_URL="$API_BASE_URL" \
    --dart-define=SUPABASE_URL="$SUPABASE_URL" \
    --dart-define=SUPABASE_ANON_KEY="$ETHIO_BUS_SUPABASE_ANON_KEY"
)

APK="$APP_PATH/build/app/outputs/flutter-apk/app-release.apk"
test -s "$APK"
bash .github/scripts/sign_android_apk.sh "$APK"
SIGNED="${APK%.apk}-signed.apk"
test -s "$SIGNED"
mkdir -p "release/$APP_KIND"
cp "$SIGNED" "release/$APP_KIND/ethio-bus-$APP_KIND-staging.apk"
(
  cd "release/$APP_KIND"
  shasum -a 256 "ethio-bus-$APP_KIND-staging.apk" | tee SHA256SUMS.txt
)
echo "Completed staging APK build: $APP_KIND"
