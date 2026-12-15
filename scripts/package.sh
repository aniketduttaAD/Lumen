#!/bin/zsh
set -euo pipefail

# Builds Lumen and writes versioned ZIP + DMG under dist/.
# Callers: README / CI / local release. No other packager in the repo.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Lumen"
BUILD_APP="$ROOT/build/$APP_NAME.app"
DIST_DIR="$ROOT/dist"
INFO_PLIST="$ROOT/VideoLock/Info.plist"

VERSION="$(
  /usr/bin/plutil -extract CFBundleShortVersionString raw -- "$INFO_PLIST" 2>/dev/null \
    || echo "1.0.0"
)"
STAGE_APP="$DIST_DIR/$APP_NAME.app"
ZIP_PATH="$DIST_DIR/${APP_NAME}-${VERSION}.zip"
DMG_PATH="$DIST_DIR/${APP_NAME}-${VERSION}.dmg"
DMG_STAGING="$DIST_DIR/.dmg-staging"

echo "▶ Building…"
"$ROOT/scripts/build.sh"

if [[ ! -d "$BUILD_APP" ]]; then
  echo "Build did not produce $BUILD_APP" >&2
  exit 1
fi

echo "▶ Packaging $APP_NAME $VERSION…"
rm -rf "$DIST_DIR"
mkdir -p "$DIST_DIR"
rm -rf "$STAGE_APP"
cp -R "$BUILD_APP" "$STAGE_APP"
xattr -dr com.apple.quarantine "$STAGE_APP" 2>/dev/null || true

# ZIP (keepParent so unzip yields Lumen.app)
rm -f "$ZIP_PATH"
ditto -c -k --sequesterRsrc --keepParent "$STAGE_APP" "$ZIP_PATH"

# DMG with Applications symlink for drag-install
rm -rf "$DMG_STAGING"
mkdir -p "$DMG_STAGING"
cp -R "$STAGE_APP" "$DMG_STAGING/$APP_NAME.app"
ln -s /Applications "$DMG_STAGING/Applications"
rm -f "$DMG_PATH"
hdiutil create \
  -volname "$APP_NAME $VERSION" \
  -srcfolder "$DMG_STAGING" \
  -ov \
  -format UDZO \
  "$DMG_PATH" >/dev/null
rm -rf "$DMG_STAGING"

# Checksums for release notes
(
  cd "$DIST_DIR"
  shasum -a 256 "$(basename "$ZIP_PATH")" "$(basename "$DMG_PATH")" > SHA256SUMS.txt
)

echo
echo "Packaged:"
echo "  $STAGE_APP"
echo "  $ZIP_PATH"
echo "  $DMG_PATH"
echo "  $DIST_DIR/SHA256SUMS.txt"
echo
echo "Install from dist: ./scripts/install.sh --from-dist"
echo "Or open the DMG and drag Lumen into Applications."
