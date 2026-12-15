#!/bin/zsh
set -euo pipefail

# Removes Lumen.app, LaunchAgent, and optional support files.
# Prefer Restore Previous Wallpaper in the app first to reinstate stock settings.

APP_NAME="Lumen"
BUNDLE_ID="com.aniketdutta.Lumen"
AGENT_LABEL="com.aniketdutta.Lumen.repair"
DEST="/Applications/$APP_NAME.app"
AGENT_PLIST="$HOME/Library/LaunchAgents/${AGENT_LABEL}.plist"
SUPPORT="$HOME/Library/Application Support/Lumen"
PREFS="$HOME/Library/Preferences/${BUNDLE_ID}.plist"
CACHES="$HOME/Library/Caches/${BUNDLE_ID}"

UID_NUM="$(id -u)"

echo "▶ Quitting $APP_NAME…"
osascript -e "tell application \"$APP_NAME\" to quit" >/dev/null 2>&1 || true
killall "$APP_NAME" 2>/dev/null || true

echo "▶ Removing LaunchAgent…"
launchctl bootout "gui/${UID_NUM}/${AGENT_LABEL}" >/dev/null 2>&1 || true
rm -f "$AGENT_PLIST"

echo "▶ Removing app…"
rm -rf "$DEST"
rm -rf "$HOME/Applications/$APP_NAME.app"

REMOVE_DATA=0
if [[ "${1:-}" == "--purge-data" ]]; then
  REMOVE_DATA=1
elif [[ -t 0 ]]; then
  printf "Also delete Lumen support files and preferences? [y/N] "
  read -r answer
  case "$answer" in
    y|Y|yes|YES) REMOVE_DATA=1 ;;
  esac
fi

if [[ "$REMOVE_DATA" -eq 1 ]]; then
  echo "▶ Removing support data…"
  rm -rf "$SUPPORT" "$CACHES"
  rm -f "$PREFS"
else
  echo "Kept support data at: $SUPPORT"
  echo "(pass --purge-data to delete without prompting)"
fi

echo "Uninstalled $APP_NAME."
echo "If Desktop/Lock still show the Lumen clip, open System Settings → Wallpaper and pick another."
