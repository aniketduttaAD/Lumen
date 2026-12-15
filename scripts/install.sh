#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Lumen"
BUNDLE_ID="com.aniketdutta.Lumen"
AGENT_LABEL="com.aniketdutta.Lumen.repair"
DEST="/Applications/$APP_NAME.app"
FROM_DIST=0

for arg in "$@"; do
  case "$arg" in
    --from-dist) FROM_DIST=1 ;;
    -h|--help)
      echo "Usage: $0 [--from-dist]"
      echo "  (default)  build then install to /Applications"
      echo "  --from-dist  install dist/Lumen.app (run package.sh first)"
      exit 0
      ;;
    *)
      echo "Unknown option: $arg" >&2
      exit 1
      ;;
  esac
done

if [[ "$FROM_DIST" -eq 1 ]]; then
  SOURCE="$ROOT/dist/$APP_NAME.app"
  if [[ ! -d "$SOURCE" ]]; then
    echo "Missing $SOURCE — run ./scripts/package.sh first." >&2
    exit 1
  fi
  echo "▶ Installing from dist…"
else
  SOURCE="$ROOT/build/$APP_NAME.app"
  echo "▶ Building…"
  "$ROOT/scripts/build.sh"
fi

if [[ ! -d "$SOURCE" ]]; then
  echo "Build did not produce $SOURCE" >&2
  exit 1
fi

echo "▶ Stopping older apps…"
osascript -e 'tell application "VideoLock" to quit' >/dev/null 2>&1 || true
osascript -e 'tell application "LoopLock" to quit' >/dev/null 2>&1 || true
osascript -e "tell application \"$APP_NAME\" to quit" >/dev/null 2>&1 || true
killall VideoLock LoopLock "$APP_NAME" 2>/dev/null || true

UID_NUM="$(id -u)"
launchctl bootout "gui/${UID_NUM}/com.aniketdutta.VideoLock.repair" >/dev/null 2>&1 || true
launchctl bootout "gui/${UID_NUM}/com.aniketdutta.LoopLock.repair" >/dev/null 2>&1 || true
launchctl bootout "gui/${UID_NUM}/${AGENT_LABEL}" >/dev/null 2>&1 || true
rm -f "$HOME/Library/LaunchAgents/com.aniketdutta.VideoLock.repair.plist"
rm -f "$HOME/Library/LaunchAgents/com.aniketdutta.LoopLock.repair.plist"
rm -rf /Applications/VideoLock.app /Applications/LoopLock.app
rm -rf "$HOME/Applications/VideoLock.app" "$HOME/Applications/LoopLock.app"
rm -rf "$HOME/Library/Caches/com.aniketdutta.VideoLock"
rm -rf "$HOME/Library/Caches/com.aniketdutta.LoopLock"
rm -f "$HOME/Library/Preferences/com.aniketdutta.VideoLock.plist"
rm -f "$HOME/Library/Preferences/com.aniketdutta.LoopLock.plist"

echo "▶ Installing to $DEST…"
rm -rf "$DEST"
cp -R "$SOURCE" "$DEST"
xattr -dr com.apple.quarantine "$DEST" 2>/dev/null || true

AGENT_DIR="$HOME/Library/LaunchAgents"
AGENT_PLIST="$AGENT_DIR/${AGENT_LABEL}.plist"
mkdir -p "$AGENT_DIR"
cat > "$AGENT_PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key>
	<string>${AGENT_LABEL}</string>
	<key>ProgramArguments</key>
	<array>
		<string>/Applications/${APP_NAME}.app/Contents/MacOS/${APP_NAME}</string>
		<string>--agent</string>
	</array>
	<key>RunAtLoad</key>
	<true/>
	<key>KeepAlive</key>
	<dict>
		<key>SuccessfulExit</key>
		<false/>
	</dict>
	<key>ThrottleInterval</key>
	<integer>10</integer>
	<key>ProcessType</key>
	<string>Background</string>
	<key>LimitLoadToSessionType</key>
	<string>Aqua</string>
	<key>AssociatedBundleIdentifiers</key>
	<array>
		<string>${BUNDLE_ID}</string>
	</array>
</dict>
</plist>
EOF

launchctl bootstrap "gui/${UID_NUM}" "$AGENT_PLIST" >/dev/null 2>&1 || true
launchctl enable "gui/${UID_NUM}/${AGENT_LABEL}" >/dev/null 2>&1 || true
launchctl kickstart -k "gui/${UID_NUM}/${AGENT_LABEL}" >/dev/null 2>&1 || true

VERSION="$(
  /usr/bin/plutil -extract CFBundleShortVersionString raw -- "$DEST/Contents/Info.plist" 2>/dev/null \
    || echo "unknown"
)"

echo
echo "Installed $DEST (v$VERSION)"
echo "Open:  open $DEST"
echo "Allow Background Items for Lumen if macOS asks."
