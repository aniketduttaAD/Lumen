#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Lumen"
BUNDLE_ID="com.aniketdutta.Lumen"
BUILD_DIR="$ROOT/build"
APP_DIR="$BUILD_DIR/$APP_NAME.app"
CONTENTS="$APP_DIR/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"
ENTITLEMENTS="$ROOT/VideoLock/VideoLock.entitlements"
IDENTITY="${CODE_SIGN_IDENTITY:-}"

if [[ -z "$IDENTITY" ]]; then
  IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development/ {print $2; exit}')"
fi
if [[ -z "$IDENTITY" ]]; then
  IDENTITY="-"
fi

rm -rf "$APP_DIR"
mkdir -p "$MACOS" "$RESOURCES"

copy_icon() {
  local iconset="$BUILD_DIR/AppIcon.iconset"
  rm -rf "$iconset"
  mkdir -p "$iconset"
  local src="$ROOT/VideoLock/Assets.xcassets/AppIcon.appiconset"
  cp "$src/AppIcon-16.png"       "$iconset/icon_16x16.png"
  cp "$src/AppIcon-16@2x.png"    "$iconset/icon_16x16@2x.png"
  cp "$src/AppIcon-32.png"       "$iconset/icon_32x32.png"
  cp "$src/AppIcon-32@2x.png"    "$iconset/icon_32x32@2x.png"
  cp "$src/AppIcon-128.png"      "$iconset/icon_128x128.png"
  cp "$src/AppIcon-128@2x.png"   "$iconset/icon_128x128@2x.png"
  cp "$src/AppIcon-256.png"      "$iconset/icon_256x256.png"
  cp "$src/AppIcon-256@2x.png"   "$iconset/icon_256x256@2x.png"
  cp "$src/AppIcon-512.png"      "$iconset/icon_512x512.png"
  cp "$src/AppIcon-512@2x.png"   "$iconset/icon_512x512@2x.png"
  if ! iconutil -c icns "$iconset" -o "$RESOURCES/AppIcon.icns" 2>/dev/null; then
    # Keep temp output inside the repo so sandboxed builds can still finish.
    local tmp_png="$BUILD_DIR/AppIcon-fallback.png"
    cp "$src/AppIcon-512@2x.png" "$tmp_png"
    if ! TMPDIR="$BUILD_DIR" sips -s format icns "$tmp_png" --out "$RESOURCES/AppIcon.icns" >/dev/null 2>&1; then
      cp "$src/AppIcon-512@2x.png" "$RESOURCES/AppIcon.icns"
    fi
    rm -f "$tmp_png"
  fi
}

write_info_plist() {
  sed -e "s/\$(PRODUCT_BUNDLE_IDENTIFIER)/$BUNDLE_ID/g" \
      "$ROOT/VideoLock/Info.plist" > "$CONTENTS/Info.plist"
  /usr/bin/plutil -replace CFBundleExecutable -string "$APP_NAME" "$CONTENTS/Info.plist"
  /usr/bin/plutil -replace CFBundleIdentifier -string "$BUNDLE_ID" "$CONTENTS/Info.plist"
  /usr/bin/plutil -replace CFBundleIconFile -string "AppIcon" "$CONTENTS/Info.plist"
}

printf 'APPL????' > "$CONTENTS/PkgInfo"

if [[ -d /Applications/Xcode.app ]]; then
  echo "Building with Xcode…"
  DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer" \
    xcodebuild \
      -project "$ROOT/VideoLock.xcodeproj" \
      -scheme "VideoLock" \
      -configuration Release \
      -derivedDataPath "$BUILD_DIR/DerivedData" \
      -destination 'platform=macOS,arch=arm64' \
      CODE_SIGN_IDENTITY="$IDENTITY" \
      DEVELOPMENT_TEAM=HQAKP6R5C8 \
      PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE_ID" \
      PRODUCT_NAME="$APP_NAME"
  BUILT="$(find "$BUILD_DIR/DerivedData/Build/Products/Release" -maxdepth 1 -name "$APP_NAME.app" | head -n 1)"
  if [[ -z "$BUILT" ]]; then
    echo "xcodebuild succeeded but Lumen.app was not found." >&2
    exit 1
  fi
  rm -rf "$APP_DIR"
  cp -R "$BUILT" "$APP_DIR"
else
  echo "Xcode.app not found; building with Swift driver…"
  SDK="$(xcrun --sdk macosx --show-sdk-path)"
  TARGET="arm64-apple-macosx26.0"
  files=("${(@f)$(find "$ROOT/VideoLock" -name '*.swift' | sort)}")
  PLUGIN_PATH="$(xcode-select -p)/usr/lib/swift/host/plugins"
  xcrun swiftc \
    -parse-as-library \
    -O \
    -plugin-path "$PLUGIN_PATH" \
    -load-plugin-library "$PLUGIN_PATH/libObservationMacros.dylib" \
    -target "$TARGET" \
    -sdk "$SDK" \
    -framework SwiftUI \
    -framework AppKit \
    -framework AVFoundation \
    -framework VideoToolbox \
    -framework CoreMedia \
    -framework CoreVideo \
    -framework UniformTypeIdentifiers \
    -framework ImageIO \
    -framework QuartzCore \
    -framework CoreGraphics \
    -o "$MACOS/$APP_NAME" \
    "${files[@]}"
  write_info_plist
  copy_icon
fi

echo "Signing with $IDENTITY…"
codesign --force --deep --options runtime --entitlements "$ENTITLEMENTS" --sign "$IDENTITY" "$APP_DIR"
codesign --verify --verbose=2 "$APP_DIR"
echo "Built $APP_DIR"
