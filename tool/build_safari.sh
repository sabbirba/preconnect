#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EXT_DIR="${ROOT_DIR}/build/safari-extension"
APP_DIR="${ROOT_DIR}/build/safari-app"
ZIP_OUT="${ROOT_DIR}/build/safari-app.zip"
APP_NAME="PreConnect Safari"
BUNDLE_ID="app.preconnect.safari"
TEAM_ID="${SAFARI_TEAM_ID:-}"

if [[ "$(uname)" != "Darwin" ]]; then
  echo "The Safari app can only be built on macOS" >&2
  exit 1
fi
if [[ -z "${TEAM_ID}" ]]; then
  echo "Set SAFARI_TEAM_ID to your Apple development team id" >&2
  exit 1
fi
if [[ ! -f "${EXT_DIR}/manifest.json" ]]; then
  echo "Run ./tool/build_extension.sh first" >&2
  exit 1
fi

rm -rf "${APP_DIR}"
mkdir -p "${APP_DIR}"

xcrun safari-web-extension-converter "${EXT_DIR}" \
  --project-location "${APP_DIR}" \
  --app-name "${APP_NAME}" \
  --bundle-identifier "${BUNDLE_ID}" \
  --macos-only \
  --no-open \
  --no-prompt \
  --copy-resources

grep -rl "app.preconnect.PreConnect-Safari" "${APP_DIR}/${APP_NAME}" | while IFS= read -r file; do
  sed -i '' "s/app\.preconnect\.PreConnect-Safari/${BUNDLE_ID}/g" "${file}"
done

xcodebuild \
  -project "${APP_DIR}/${APP_NAME}/${APP_NAME}.xcodeproj" \
  -scheme "${APP_NAME}" \
  -configuration Release \
  -derivedDataPath "${APP_DIR}/derived" \
  -allowProvisioningUpdates \
  DEVELOPMENT_TEAM="${TEAM_ID}" \
  build

APP_PATH="${APP_DIR}/derived/Build/Products/Release/${APP_NAME}.app"
if [[ ! -d "${APP_PATH}" ]]; then
  echo "Safari app was not built" >&2
  exit 1
fi

rm -f "${ZIP_OUT}"
ditto -c -k --keepParent "${APP_PATH}" "${ZIP_OUT}"

echo "Safari app: ${APP_PATH} (Archive: ${ZIP_OUT})"
echo "Turn on Develop, Allow Unsigned Extensions in Safari, then enable ${APP_NAME} in Safari Settings, Extensions"
