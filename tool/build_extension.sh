#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

NO_PUB=0
OUT_DIR=""
for arg in "$@"; do
  case "$arg" in
    --no-pub) NO_PUB=1 ;;
    --out-dir=*) OUT_DIR="${arg#--out-dir=}" ;;
    -*)
      echo "Unknown option: $arg" >&2; exit 1
      ;;
    *) OUT_DIR="$arg" ;;
  esac
done
OUT_DIR="${OUT_DIR:-${ROOT_DIR}/build/chrome-extension}"

ZIP_OUT="${ZIP_OUT:-${ROOT_DIR}/build/chrome-extension.zip}"
FIREFOX_DIR="${ROOT_DIR}/build/firefox-extension"
FIREFOX_ZIP="${ROOT_DIR}/build/firefox-extension.zip"
SAFARI_DIR="${ROOT_DIR}/build/safari-extension"
COMMON_DIR="${ROOT_DIR}/build/extension-common"

VERSION_OUTPUT="$("${ROOT_DIR}/tool/sync_versions.sh" read)"
APP_VERSION="$(printf '%s\n' "${VERSION_OUTPUT}" | sed -n '1p')"
APP_BUILD_NUMBER="$(printf '%s\n' "${VERSION_OUTPUT}" | sed -n '2p')"
if [[ -z "${APP_VERSION}" || -z "${APP_BUILD_NUMBER}" ]]; then
  echo "Unable to parse version output from sync_versions.sh" >&2
  exit 1
fi
if [[ ! "${APP_BUILD_NUMBER}" =~ ^[0-9]+$ ]]; then
  echo "Unable to parse app build number for Chrome manifest versioning" >&2
  exit 1
fi

CHROME_BUILD_NUMBER=${APP_BUILD_NUMBER}
IFS='.' read -r APP_MAJOR APP_MINOR APP_PATCH <<<"${APP_VERSION}"
if [[ -z "${APP_MAJOR}" || -z "${APP_MINOR}" || -z "${APP_PATCH}" ]]; then
  echo "Unable to parse app version for Chrome manifest versioning" >&2
  exit 1
fi
CHROME_BUILD_NUMBER_SUFFIX=$((CHROME_BUILD_NUMBER % 10000))
CHROME_VERSION_SUFFIX=$((10000 + CHROME_BUILD_NUMBER_SUFFIX))
if ((CHROME_VERSION_SUFFIX > 65535)); then
  echo "Chrome version suffix ${CHROME_VERSION_SUFFIX} exceeds the manifest limit of 65535" >&2
  exit 1
fi
CHROME_VERSION="${APP_MAJOR}.${APP_MINOR}.${APP_PATCH}.${CHROME_VERSION_SUFFIX}"
CHROME_VERSION_NAME="${APP_VERSION}+${APP_BUILD_NUMBER}"
FIREFOX_VERSION="${APP_VERSION}.${APP_BUILD_NUMBER}"
FLUTTER_WEB_BASE_HREF="/"
FLUTTER_WEB_OPTIMIZATION_LEVEL="4"

cleanup() {
  rm -rf "${COMMON_DIR}"
}
trap cleanup EXIT

rm -rf "${OUT_DIR}" "${FIREFOX_DIR}" "${SAFARI_DIR}" "${COMMON_DIR}"
mkdir -p "${COMMON_DIR}"
rm -rf "${ROOT_DIR}/.dart_tool/flutter_build"

NO_PUB_FLAG=""
if [[ "${NO_PUB}" == "1" ]]; then
  NO_PUB_FLAG="--no-pub"
fi

flutter build web \
  --release \
  --tree-shake-icons \
  --csp \
  --no-wasm-dry-run \
  --no-web-resources-cdn \
  --base-href="${FLUTTER_WEB_BASE_HREF}" \
  --build-name="${APP_VERSION}" \
  --build-number="${APP_BUILD_NUMBER}" \
  --optimization-level="${FLUTTER_WEB_OPTIMIZATION_LEVEL}" \
  --dart-define="APP_VERSION=${APP_VERSION}" \
  --dart-define="APP_BUILD_NUMBER=${APP_BUILD_NUMBER}" \
  --target="${ROOT_DIR}/web/extension_app.dart" \
  --output="${COMMON_DIR}" \
  ${NO_PUB_FLAG}

for f in \
  manifest.json \
  favicon.png \
  touch_icon.png \
  auto_logout.js \
  remove_hash.js \
  index.html; do
  src="${ROOT_DIR}/web/${f}"
  if [[ -f "${src}" ]]; then
    cp "${src}" "${COMMON_DIR}/"
  fi
done
if [[ -d "${ROOT_DIR}/web/icons" ]]; then
  cp -R "${ROOT_DIR}/web/icons" "${COMMON_DIR}/"
fi

rm -f "${COMMON_DIR}/_headers"

perl -0pi -e 's/serviceWorkerSettings:\s*\{\s*serviceWorkerVersion:\s*"[^"]+"[^}]*\}/serviceWorkerSettings: null/s' \
  "${COMMON_DIR}/flutter_bootstrap.js"
perl -0pi -e 's#_flutter\.loader\.load\(\{\s*serviceWorkerSettings:\s*null\s*\}\);#_flutter.loader.load({serviceWorkerSettings:null,config:{renderer:"canvaskit",canvasKitBaseUrl:"canvaskit/",canvasKitVariant:"auto"}});#s' \
  "${COMMON_DIR}/flutter_bootstrap.js"
rm -f "${COMMON_DIR}/flutter_service_worker.js"

perl -0pi -e 's#https://www\.gstatic\.com/flutter-canvaskit#canvaskit#g' \
  "${COMMON_DIR}"/*.js

perl -pi -e 's#new Function\((\w+)\)\(\)#throw Error("Unsupported")#g' \
  "${COMMON_DIR}/main.dart.js"

dart compile js \
  "${ROOT_DIR}/web/background.dart" \
  -O4 \
  -o "${COMMON_DIR}/background.dart.js"

if remote_code_match="$(grep -n -r --include="*.js" -E \
  "unpkg\.com|gstatic\.com/flutter-canvaskit|gstatic\.com/firebasejs|eval\(|new Function" \
  "${COMMON_DIR}" 2>/dev/null)"; then
  echo "Unexpected remote code reference found in extension JS output" >&2
  printf '%s\n' "${remote_code_match}" >&2
  exit 1
fi

find "${COMMON_DIR}" -type f \( \
  -name '*.map' -o \
  -name '*.symbols' -o \
  -name '*.deps' \
  \) -delete
find "${COMMON_DIR}" -type f -name '*.dart' -delete
find "${COMMON_DIR}/canvaskit" -maxdepth 1 -type f \
  ! -name 'canvaskit.js' \
  ! -name 'canvaskit.wasm' \
  -delete
rm -rf \
  "${COMMON_DIR}/canvaskit/experimental_webparagraph" \
  "${COMMON_DIR}/canvaskit/webparagraph"

for required_file in \
  canvaskit/canvaskit.js \
  canvaskit/canvaskit.wasm \
  canvaskit/chromium/canvaskit.js \
  canvaskit/chromium/canvaskit.wasm; do
  if [[ ! -f "${COMMON_DIR}/${required_file}" ]]; then
    echo "Missing local CanvasKit resource: ${required_file}" >&2
    exit 1
  fi
done

python3 -c "
from pathlib import Path

for rel_path in ['canvaskit/canvaskit.js', 'canvaskit/chromium/canvaskit.js']:
    target = Path('${COMMON_DIR}') / rel_path
    if not target.exists():
        continue
    content = target.read_text()
    p1_src = '2===v.version?y.texImage2D(y.TEXTURE_2D,0,y.RGBA,l.width,l.height,0,y.RGBA,y.UNSIGNED_BYTE,h):y.texImage2D(y.TEXTURE_2D,0,y.RGBA,y.RGBA,y.UNSIGNED_BYTE,h)'
    p1_dst = 'try{2===v.version?y.texImage2D(y.TEXTURE_2D,0,y.RGBA,l.width,l.height,0,y.RGBA,y.UNSIGNED_BYTE,h):y.texImage2D(y.TEXTURE_2D,0,y.RGBA,y.RGBA,y.UNSIGNED_BYTE,h)}catch(_){try{y.texImage2D(y.TEXTURE_2D,0,y.RGBA,l.width||1,l.height||1,0,y.RGBA,y.UNSIGNED_BYTE,null)}catch(_){}}'
    p2_src = '2===z.version?t.texImage2D(t.TEXTURE_2D,0,t.RGBA,l.width,l.height,0,t.RGBA,t.UNSIGNED_BYTE,h):t.texImage2D(t.TEXTURE_2D,0,t.RGBA,t.RGBA,t.UNSIGNED_BYTE,h)'
    p2_dst = 'try{2===z.version?t.texImage2D(t.TEXTURE_2D,0,t.RGBA,l.width,l.height,0,t.RGBA,t.UNSIGNED_BYTE,h):t.texImage2D(t.TEXTURE_2D,0,t.RGBA,t.RGBA,t.UNSIGNED_BYTE,h)}catch(_){try{t.texImage2D(t.TEXTURE_2D,0,t.RGBA,l.width||1,l.height||1,0,t.RGBA,t.UNSIGNED_BYTE,null)}catch(_){}}'
    if p1_src in content:
        content = content.replace(p1_src, p1_dst)
    if p2_src in content:
        content = content.replace(p2_src, p2_dst)
    target.write_text(content)
"

if ! grep -q 'renderer:"canvaskit"' "${COMMON_DIR}/flutter_bootstrap.js"; then
  echo "Flutter extension bootstrap is not configured for CanvasKit" >&2
  exit 1
fi

mkdir -p "${OUT_DIR}"
mkdir -p "${FIREFOX_DIR}"
mkdir -p "${SAFARI_DIR}"
cp -R "${COMMON_DIR}/." "${OUT_DIR}/"
cp -R "${COMMON_DIR}/." "${FIREFOX_DIR}/"
cp -R "${COMMON_DIR}/." "${SAFARI_DIR}/"

rm -f "${OUT_DIR}/canvaskit/canvaskit.js" "${OUT_DIR}/canvaskit/canvaskit.wasm"
rm -rf "${FIREFOX_DIR}/canvaskit/chromium" "${SAFARI_DIR}/canvaskit/chromium"
rm -f "${OUT_DIR}"/file.{html,js} "${FIREFOX_DIR}"/file.{html,js}
perl -pi -e 's#canvasKitVariant:"auto"#canvasKitVariant:"chromium"#' "${OUT_DIR}/flutter_bootstrap.js"
perl -pi -e 's#canvasKitVariant:"auto"#canvasKitVariant:"full"#' "${FIREFOX_DIR}/flutter_bootstrap.js" "${SAFARI_DIR}/flutter_bootstrap.js"
if ! grep -q 'canvasKitVariant:"chromium"' "${OUT_DIR}/flutter_bootstrap.js" ||
  ! grep -q 'canvasKitVariant:"full"' "${FIREFOX_DIR}/flutter_bootstrap.js"; then
  echo "Unable to pin the CanvasKit variant for each browser" >&2
  exit 1
fi

python3 -c "
import json
manifest_path = '${OUT_DIR}/manifest.json'
with open(manifest_path, 'r') as f:
    d = json.load(f)
d['version'] = '${CHROME_VERSION}'
d['version_name'] = '${CHROME_VERSION_NAME}'
d.pop('sidebar_action', None)
d.pop('browser_specific_settings', None)
csp = d.get('content_security_policy', {}).get('extension_pages', '')
if \"'self'\" not in csp or \"'wasm-unsafe-eval'\" not in csp:
    raise SystemExit('Chrome extension CSP does not permit local CanvasKit WASM')
with open(manifest_path, 'w') as f:
    json.dump(d, f, indent=2)
"

python3 -c "
import json
manifest_path = '${FIREFOX_DIR}/manifest.json'
with open(manifest_path, 'r') as f:
    d = json.load(f)
d['version'] = '${FIREFOX_VERSION}'
d.pop('version_name', None)
d.pop('side_panel', None)
if 'permissions' in d:
    d['permissions'] = [p for p in d['permissions'] if p not in ('sidePanel', 'gcm', 'commands')]
if 'background' in d and 'service_worker' in d['background']:
    d['background']['scripts'] = [d['background'].pop('service_worker')]
csp = d.get('content_security_policy', {}).get('extension_pages', '')
if \"'self'\" not in csp or \"'wasm-unsafe-eval'\" not in csp:
    raise SystemExit('Firefox extension CSP does not permit local CanvasKit WASM')
with open(manifest_path, 'w') as f:
    json.dump(d, f, indent=2)
"

python3 -c "
import json
manifest_path = '${SAFARI_DIR}/manifest.json'
with open(manifest_path, 'r') as f:
    d = json.load(f)
d['version'] = '${APP_VERSION}'
d.pop('version_name', None)
for key in ('side_panel', 'sidebar_action', 'browser_specific_settings', 'optional_permissions'):
    d.pop(key, None)
if 'permissions' in d:
    d['permissions'] = [p for p in d['permissions'] if p not in ('sidePanel', 'gcm', 'notifications', 'commands')]
d['icons'] = {size: 'assets/assets/icon.png' for size in ('48', '96', '128', '512')}
d['action']['default_icon'] = 'assets/assets/icon.png'
d['action']['default_popup'] = 'index.html'
if 'background' in d and 'service_worker' in d['background']:
    d['background']['scripts'] = [d['background'].pop('service_worker')]
    d['background']['persistent'] = False
csp = d.get('content_security_policy', {}).get('extension_pages', '')
if \"'self'\" not in csp or \"'wasm-unsafe-eval'\" not in csp:
    raise SystemExit('Safari extension CSP does not permit local CanvasKit WASM')
with open(manifest_path, 'w') as f:
    json.dump(d, f, indent=2)
"
perl -pi -e 's#WebAssembly\.compileStreaming\((\w+\(\))\)#$1.then(r=>r.arrayBuffer()).then(b=>WebAssembly.compile(b))#' "${SAFARI_DIR}/flutter_bootstrap.js"
if grep -q 'WebAssembly.compileStreaming' "${SAFARI_DIR}/flutter_bootstrap.js"; then
  echo "Unable to load CanvasKit without streaming for Safari" >&2
  exit 1
fi
perl -0pi -e 's#<base href="\$FLUTTER_BASE_HREF" />#<base href="./" />#; s#(html,\s*body \{\s*margin: 0;\s*)width: 100%;(\s*)height: 100%;#$1width: 420px;$2height: 600px;#; s#</style>#\@media (max-device-width: 500px) { html, body { width: 100%; height: 100%; } }</style>#' "${SAFARI_DIR}/index.html"
if ! grep -q '<base href="./" />' "${SAFARI_DIR}/index.html" ||
  ! grep -q '@media (max-device-width: 500px)' "${SAFARI_DIR}/index.html"; then
  echo "Unable to prepare the Safari page" >&2
  exit 1
fi

find "${OUT_DIR}" -name '.DS_Store' -delete
find "${FIREFOX_DIR}" -name '.DS_Store' -delete
find "${SAFARI_DIR}" -name '.DS_Store' -delete

mkdir -p "$(dirname "${ZIP_OUT}")"
rm -f "${ZIP_OUT}"
(cd "${OUT_DIR}" && zip -9 -qr "${ZIP_OUT}" . -x "*.DS_Store" -x "__MACOSX*")

mkdir -p "$(dirname "${FIREFOX_ZIP}")"
rm -f "${FIREFOX_ZIP}"
(cd "${FIREFOX_DIR}" && zip -9 -qr "${FIREFOX_ZIP}" . -x "*.DS_Store" -x "__MACOSX*")

echo "Build complete!"
echo "Chrome extension: ${OUT_DIR} (Archive: ${ZIP_OUT})"
echo "Firefox extension: ${FIREFOX_DIR} (Archive: ${FIREFOX_ZIP})"
echo "Safari extension: ${SAFARI_DIR}"
