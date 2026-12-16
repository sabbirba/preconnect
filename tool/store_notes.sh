#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHANGELOG="${ROOT_DIR}/CHANGELOG.md"
NOTES="${ROOT_DIR}/android/fastlane/metadata/android/en-US/changelogs/default.txt"
PLAY_LIMIT=480
APPLE_LIMIT=4000

VERSION="$(sed -n 's/^version:[[:space:]]*\([0-9.]*\).*/\1/p' "${ROOT_DIR}/pubspec.yaml")"
LATEST="$(awk -F '[][]' '/^## \[[0-9]/ { print $2; exit }' "${CHANGELOG}")"

if [[ "${LATEST}" != "${VERSION}" ]]; then
  echo "CHANGELOG.md starts at ${LATEST:-no version}, but pubspec.yaml is ${VERSION}. Add a ${VERSION} section." >&2
  exit 1
fi

SECTION="$(awk '/^## \[[0-9]/ { if (found) exit; found = 1; next } found && NF' "${CHANGELOG}")"

if [[ -z "${SECTION}" ]]; then
  echo "CHANGELOG.md has no notes for ${VERSION}." >&2
  exit 1
fi

if (( ${#SECTION} > APPLE_LIMIT )); then
  echo "The ${VERSION} notes are ${#SECTION} characters. Shorten them to ${APPLE_LIMIT} for the App Store." >&2
  exit 1
fi

mkdir -p "$(dirname "${NOTES}")"
sed 's/^[-*] /• /' <<< "${SECTION}" | awk -v max="${PLAY_LIMIT}" '
  {
    len += length($0) + (len > 0)
    if (len <= max) print
  }
' > "${NOTES}"

if [[ ! -s "${NOTES}" ]]; then
  echo "The first ${VERSION} entry is longer than ${PLAY_LIMIT} characters. Shorten it for Google Play." >&2
  exit 1
fi

cat "${NOTES}"
