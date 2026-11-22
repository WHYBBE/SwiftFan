#!/usr/bin/env bash
# 将 SPM 可执行文件打包为简易 .app，便于 Dock / 访达启动
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

APP_NAME="SwiftFan"
BUILD_DIR="$ROOT/.build/release"
APP_DIR="$ROOT/dist/${APP_NAME}.app"
CONTENTS="$APP_DIR/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"

echo "→ Building..."
swift build -c release --product SwiftFan
swift build -c release --product SwiftFanHelper

echo "→ Packaging ${APP_NAME}.app..."
rm -rf "$APP_DIR"
mkdir -p "$MACOS" "$RESOURCES"

cp "$BUILD_DIR/$APP_NAME" "$MACOS/$APP_NAME"
chmod +x "$MACOS/$APP_NAME"

# 同包附带 helper，便于应用内「安装 Helper」定位
if [[ -x "$BUILD_DIR/SwiftFanHelper" ]]; then
  cp "$BUILD_DIR/SwiftFanHelper" "$MACOS/SwiftFanHelper"
  chmod +x "$MACOS/SwiftFanHelper"
fi

# 应用图标：从 Assets.xcassets 的 AppIcon 生成 .icns
ICONSET_SRC="$ROOT/Sources/SwiftFan/Resources/Assets.xcassets/AppIcon.appiconset"
if [[ -d "$ICONSET_SRC" ]]; then
  echo "→ Building AppIcon.icns..."
  TMP_ICONSET="$(mktemp -d)/AppIcon.iconset"
  mkdir -p "$TMP_ICONSET"
  cp "$ICONSET_SRC/appicon-mac-16@1x.png"   "$TMP_ICONSET/icon_16x16.png"
  cp "$ICONSET_SRC/appicon-mac-16@2x.png"   "$TMP_ICONSET/icon_16x16@2x.png"
  cp "$ICONSET_SRC/appicon-mac-32@1x.png"   "$TMP_ICONSET/icon_32x32.png"
  cp "$ICONSET_SRC/appicon-mac-32@2x.png"   "$TMP_ICONSET/icon_32x32@2x.png"
  cp "$ICONSET_SRC/appicon-mac-128@1x.png"  "$TMP_ICONSET/icon_128x128.png"
  cp "$ICONSET_SRC/appicon-mac-128@2x.png"  "$TMP_ICONSET/icon_128x128@2x.png"
  cp "$ICONSET_SRC/appicon-mac-256@1x.png"  "$TMP_ICONSET/icon_256x256.png"
  cp "$ICONSET_SRC/appicon-mac-256@2x.png"  "$TMP_ICONSET/icon_256x256@2x.png"
  cp "$ICONSET_SRC/appicon-mac-512@1x.png"  "$TMP_ICONSET/icon_512x512.png"
  cp "$ICONSET_SRC/appicon-mac-512@2x.png"  "$TMP_ICONSET/icon_512x512@2x.png"
  iconutil -c icns "$TMP_ICONSET" -o "$RESOURCES/AppIcon.icns"
  rm -rf "$(dirname "$TMP_ICONSET")"
fi

# Info.plist
cat > "$CONTENTS/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleIdentifier</key>
	<string>me.whynbnb.SwiftFan</string>
	<key>CFBundleName</key>
	<string>SwiftFan</string>
	<key>CFBundleDevelopmentRegion</key>
	<string>zh-Hans</string>
	<key>CFBundleDisplayName</key>
	<string>SwiftFan</string>
	<key>CFBundleVersion</key>
	<string>1</string>
	<key>CFBundleShortVersionString</key>
	<string>1.1</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleExecutable</key>
	<string>SwiftFan</string>
	<key>CFBundleIconFile</key>
	<string>AppIcon</string>
	<key>LSMinimumSystemVersion</key>
	<string>15.0</string>
	<key>LSUIElement</key>
	<false/>
	<key>NSHighResolutionCapable</key>
	<true/>
	<key>NSPrincipalClass</key>
	<string>NSApplication</string>
	<key>NSSupportsAutomaticTermination</key>
	<false/>
	<key>NSSupportsSuddenTermination</key>
	<false/>
</dict>
</plist>
PLIST

# PkgInfo
echo -n "APPL????" > "$CONTENTS/PkgInfo"

# 本地化：Bundle.main 需要 lproj 位于 Contents/Resources
for LANG in en zh-Hans; do
  if [[ -d "$ROOT/Sources/SwiftFan/Resources/$LANG.lproj" ]]; then
    cp -R "$ROOT/Sources/SwiftFan/Resources/$LANG.lproj" "$RESOURCES/"
  fi
done

echo "✓ Created $APP_DIR"
echo "  open \"$APP_DIR\""
