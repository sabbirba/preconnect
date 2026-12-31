#!/usr/bin/env bash
set -euo pipefail

PLATFORM="${1:-}"
DERIVED_DATA="${2:?Usage: compile_early.sh ios|macos <derived data folder>}"

case "${PLATFORM}" in
  ios) SETTINGS=Flutter/Generated.xcconfig SDK=iphoneos PRODUCTS=Release-iphoneos ;;
  macos) SETTINGS=Flutter/ephemeral/Flutter-Generated.xcconfig SDK=macosx PRODUCTS=Release ;;
  *)
    echo "Unknown platform ${PLATFORM}." >&2; exit 1
    ;;
esac

PLATFORM_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../${PLATFORM}" && pwd)"
cd "${PLATFORM_DIR}"

if [[ "${3:-}" != "locked" ]]; then
  exec /usr/bin/lockf -k Flutter/ephemeral/compile.lock ../tool/compile_early.sh "${PLATFORM}" "${DERIVED_DATA}" locked
fi

while IFS= read -r setting; do
  if [[ "${setting}" =~ ^[A-Z_]+= ]]; then
    export "${setting?}"
  fi
done <"${SETTINGS}"

export ACTION=install
export ARCHS=arm64
export CONFIGURATION=Release
export SRCROOT="${PLATFORM_DIR}"
export SOURCE_ROOT="${PLATFORM_DIR}"
SDKROOT="$(xcrun --sdk "${SDK}" --show-sdk-path)"
export SDKROOT
export BUILT_PRODUCTS_DIR="${DERIVED_DATA}/Build/Intermediates.noindex/ArchiveIntermediates/Runner/BuildProductsPath/${PRODUCTS}"

export REAL_FLUTTER_ROOT="${FLUTTER_ROOT}"
FLUTTER_ROOT="$(mktemp -d)"
export FLUTTER_ROOT
trap 'rm -rf "${FLUTTER_ROOT}"' EXIT
mkdir "${FLUTTER_ROOT}/bin"
cat >"${FLUTTER_ROOT}/bin/flutter" <<'SHIM'
#!/usr/bin/env bash
arguments=()
for argument in "${@:1:$#-1}"; do
  [[ "${argument}" == --build-* ]] || arguments+=("${argument}")
done
export FLUTTER_ROOT="${REAL_FLUTTER_ROOT}"
exec "${FLUTTER_ROOT}/bin/flutter" "${arguments[@]}" kernel_snapshot_program
SHIM
chmod +x "${FLUTTER_ROOT}/bin/flutter"

"${REAL_FLUTTER_ROOT}/bin/cache/dart-sdk/bin/dart" "${REAL_FLUTTER_ROOT}/packages/flutter_tools/bin/xcode_backend.dart" build "${PLATFORM}"
