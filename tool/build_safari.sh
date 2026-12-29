#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EXT_DIR="${ROOT_DIR}/build/safari-extension"
APP_DIR="${ROOT_DIR}/build/safari-app"
ZIP_OUT="${ROOT_DIR}/build/safari-app.zip"
APP_NAME="PreConnect Safari"
BUNDLE_ID="app.preconnect.safari"
PROJECT_DIR="${APP_DIR}/${APP_NAME}"
ICON_DIR="${PROJECT_DIR}/${APP_NAME}/Assets.xcassets/AppIcon.appiconset"
ARCHIVE="${APP_DIR}/${APP_NAME}.xcarchive"
APP_PATH="${ARCHIVE}/Products/Applications/${APP_NAME}.app"

if [[ ! -f "${EXT_DIR}/manifest.json" ]]; then
  echo "Run ./tool/build_extension.sh first" >&2
  exit 1
fi
VERSION="$(plutil -extract version raw "${EXT_DIR}/manifest.json")"

rm -rf "${APP_DIR}" "${ZIP_OUT}"
mkdir -p "${APP_DIR}"

xcrun safari-web-extension-converter "${EXT_DIR}" \
  --project-location "${APP_DIR}" \
  --app-name "${APP_NAME}" \
  --bundle-identifier "${BUNDLE_ID}" \
  --macos-only \
  --no-open \
  --no-prompt \
  --copy-resources

grep -rl "app.preconnect.PreConnect-Safari" "${PROJECT_DIR}" | while IFS= read -r file; do
  sed -i '' "s/app\.preconnect\.PreConnect-Safari/${BUNDLE_ID}/g" "${file}"
done

rm -r "${ICON_DIR}"
cp -R "${ROOT_DIR}/macos/Runner/Assets.xcassets/AppIcon.appiconset" "${ICON_DIR}"

xcodebuild archive \
  -project "${PROJECT_DIR}/${APP_NAME}.xcodeproj" \
  -scheme "${APP_NAME}" \
  -configuration Release \
  -destination "generic/platform=macOS" \
  -derivedDataPath "${APP_DIR}/derived" \
  -archivePath "${ARCHIVE}" \
  -quiet \
  DEVELOPMENT_TEAM="DN5U548MGK" \
  CODE_SIGN_STYLE=Manual \
  CODE_SIGN_IDENTITY="Developer ID Application" \
  MACOSX_DEPLOYMENT_TARGET=14.0 \
  MARKETING_VERSION="${VERSION}" \
  CURRENT_PROJECT_VERSION="${VERSION}"

ditto -c -k --keepParent "${APP_PATH}" "${ZIP_OUT}"
if [[ -n "${APPLE_KEY_FILE:-}" ]]; then
  xcrun notarytool submit "${ZIP_OUT}" \
    --key "${APPLE_KEY_FILE}" \
    --key-id "${APPLE_KEY_ID}" \
    --issuer "${APPLE_ISSUER_ID}" \
    --wait
  xcrun stapler staple "${APP_PATH}"
  rm "${ZIP_OUT}"
  ditto -c -k --keepParent "${APP_PATH}" "${ZIP_OUT}"
fi

rm -rf "${APP_DIR}"

echo "Safari app: ${ZIP_OUT}"
