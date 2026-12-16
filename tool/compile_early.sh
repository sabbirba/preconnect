#!/usr/bin/env bash
set -euo pipefail

DERIVED_DATA="${1:?Usage: compile_early.sh <derived data folder>}"
MACOS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../macos" && pwd)"
cd "${MACOS_DIR}"

if [[ "${2:-}" != "locked" ]]; then
  exec /usr/bin/lockf -k Flutter/ephemeral/compile.lock "../tool/compile_early.sh" "${DERIVED_DATA}" locked
fi

while IFS= read -r setting; do
  if [[ "${setting}" =~ ^[A-Z_]+= ]]; then
    export "${setting?}"
  fi
done < Flutter/ephemeral/Flutter-Generated.xcconfig

export ACTION=install
export ARCHS=arm64
export CONFIGURATION=Release
export SRCROOT="${MACOS_DIR}"
export SOURCE_ROOT="${MACOS_DIR}"
export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"
export BUILT_PRODUCTS_DIR="${DERIVED_DATA}/Build/Intermediates.noindex/ArchiveIntermediates/Runner/BuildProductsPath/Release"

export REAL_FLUTTER_ROOT="${FLUTTER_ROOT}"
export FLUTTER_ROOT="$(mktemp -d)"
trap 'rm -rf "${FLUTTER_ROOT}"' EXIT
mkdir "${FLUTTER_ROOT}/bin"
cat > "${FLUTTER_ROOT}/bin/flutter" <<'SHIM'
#!/usr/bin/env bash
arguments=()
for argument in "${@:1:$#-1}"; do
  [[ "${argument}" == --build-* ]] || arguments+=("${argument}")
done
export FLUTTER_ROOT="${REAL_FLUTTER_ROOT}"
exec "${FLUTTER_ROOT}/bin/flutter" "${arguments[@]}" kernel_snapshot_program
SHIM
chmod +x "${FLUTTER_ROOT}/bin/flutter"

"${REAL_FLUTTER_ROOT}/bin/cache/dart-sdk/bin/dart" "${REAL_FLUTTER_ROOT}/packages/flutter_tools/bin/xcode_backend.dart" build macos
