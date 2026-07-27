#!/usr/bin/env bash
# 使用 Xcode 工程 Archive 并导出 .app 到 dist/
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

if [[ ! -d SwiftFan.xcodeproj ]]; then
  ./scripts/generate-xcode.sh
fi

DERIVED="${ROOT}/.derivedData"
ARCHIVE="${ROOT}/dist/SwiftFan.xcarchive"
EXPORT_DIR="${ROOT}/dist/export"
APP_OUT="${ROOT}/dist/SwiftFan.app"

mkdir -p dist
rm -rf "$DERIVED" "$ARCHIVE" "$EXPORT_DIR" "$APP_OUT"

echo "→ Building Helper (Release)..."
xcodebuild \
  -project SwiftFan.xcodeproj \
  -scheme SwiftFanHelper \
  -configuration Release \
  -derivedDataPath "$DERIVED" \
  build \
  CODE_SIGNING_ALLOWED=YES

echo "→ Archiving SwiftFan (Release)..."
xcodebuild \
  -project SwiftFan.xcodeproj \
  -scheme SwiftFan \
  -configuration Release \
  -derivedDataPath "$DERIVED" \
  -archivePath "$ARCHIVE" \
  archive \
  CODE_SIGNING_ALLOWED=YES

# 从 archive 取出 .app（本地开发可直接用；正式分发再走 Export）
ARCHIVED_APP=$(find "$ARCHIVE/Products" -name "SwiftFan.app" -type d | head -1)
if [[ -z "$ARCHIVED_APP" ]]; then
  echo "Archive 中未找到 SwiftFan.app" >&2
  exit 1
fi

cp -R "$ARCHIVED_APP" "$APP_OUT"

# 确保 Helper 在 app 包内
HELPER_BIN="${DERIVED}/Build/Products/Release/SwiftFanHelper"
if [[ -x "$HELPER_BIN" ]]; then
  cp -f "$HELPER_BIN" "$APP_OUT/Contents/MacOS/SwiftFanHelper"
  chmod +x "$APP_OUT/Contents/MacOS/SwiftFanHelper"
fi

echo "✓ App: $APP_OUT"
echo "  open \"$APP_OUT\""
