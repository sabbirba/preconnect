#!/usr/bin/env bash
set -euo pipefail

EXT_DIR="${SRCROOT}/../build/safari-extension"

if [[ -f "${EXT_DIR}/manifest.json" ]]; then
  ditto "${EXT_DIR}" "${TARGET_BUILD_DIR}/${UNLOCALIZED_RESOURCES_FOLDER_PATH}"
elif [[ "${ACTION}" == "install" ]]; then
  echo "error: Run ./tool/build_extension.sh first"
  exit 1
fi
