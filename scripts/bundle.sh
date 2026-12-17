#!/usr/bin/env bash
# Builds Appdex in release mode and wraps it in a signed .app bundle.
#   scripts/bundle.sh            -> build/Appdex.app
#   scripts/bundle.sh --install  -> installs it to ~/Applications (and removes
#                                   the build/ copy; restarts Appdex if running)
set -euo pipefail

cd "$(dirname "$0")/.."
# The native build system works with just the Command Line Tools installed.
BUILD=(swift build -c release --build-system native)
"${BUILD[@]}"

APP=build/Appdex.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$("${BUILD[@]}" --show-bin-path 2>/dev/null)/Appdex" "$APP/Contents/MacOS/Appdex"
cp Resources/Info.plist "$APP/Contents/Info.plist"
# Launch agent behind "Start at login" (registered via SMAppService.agent).
mkdir -p "$APP/Contents/Library/LaunchAgents"
cp Resources/LaunchAgents/*.plist "$APP/Contents/Library/LaunchAgents/"
if [[ -f Resources/AppIcon.icns ]]; then
  cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
fi

# Ad-hoc signature: enough for local use.
codesign --force --sign - "$APP"
echo "Built $PWD/$APP"

if [[ "${1:-}" == "--install" ]]; then
  DEST="$HOME/Applications/Appdex.app"
  LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
  mkdir -p "$HOME/Applications"
  WAS_RUNNING=$(pgrep -x Appdex >/dev/null && echo 1 || echo 0)
  osascript -e 'quit app "Appdex"' 2>/dev/null || true
  rm -rf "$DEST"
  cp -R "$APP" "$DEST"
  # "Start at login" opens Appdex by bundle ID; leave only the installed copy
  # for LaunchServices to find.
  "$LSREGISTER" -u "$PWD/$APP" 2>/dev/null || true
  rm -rf "$APP"
  "$LSREGISTER" -f "$DEST"
  echo "Installed $DEST"
  if [[ "$WAS_RUNNING" == 1 ]]; then
    open -g "$DEST" --args --background
    echo "Restarted Appdex in the background"
  fi
fi
