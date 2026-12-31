#!/usr/bin/env bash
set -euo pipefail

PLATFORM="${1:?Usage: trim_flutter.sh ios|macos}"
cd "${FLUTTER_ROOT:?FLUTTER_ROOT is not set}"

if [[ -f .git/shallow ]]; then
  echo "Flutter is already trimmed."
  exit 0
fi

CACHE="${FLUTTER_ROOT}/bin/cache"
ENGINE="${CACHE}/artifacts/engine"

case "${PLATFORM}" in
  ios) UNUSED=(darwin-x64-profile darwin-x64-release ios ios-profile) ;;
  macos) UNUSED=(darwin-x64-profile ios ios-profile ios-release) ;;
  *)
    echo "Unknown platform ${PLATFORM}." >&2; exit 1
    ;;
esac

empty() {
  if [[ -d "$1" ]]; then
    find "$1" -mindepth 1 ! -path "$1/LICENSE" -delete
  fi
}

for name in "${UNUSED[@]}"; do
  empty "${ENGINE}/${name}"
done
for directory in "${ENGINE}"/android-*; do
  empty "${directory}"
done
empty "${CACHE}/flutter_web_sdk"
empty "${CACHE}/downloads"

git rev-parse HEAD >.git/shallow
git for-each-ref --format='%(refname)' --no-contains HEAD | while read -r ref; do
  git update-ref -d "${ref}"
done
git reflog expire --expire=now --all
git gc --quiet --prune=now
