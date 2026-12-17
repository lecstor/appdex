#!/usr/bin/env bash
# Builds Appdex in release mode and wraps it in a signed .app bundle.
#   scripts/bundle.sh            -> build/Appdex.app
#   scripts/bundle.sh --install  -> also copies it to ~/Applications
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
if [[ -f Resources/AppIcon.icns ]]; then
  cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
fi

# Ad-hoc signature: enough for local use.
codesign --force --sign - "$APP"
echo "Built $PWD/$APP"

if [[ "${1:-}" == "--install" ]]; then
  DEST="$HOME/Applications/Appdex.app"
  mkdir -p "$HOME/Applications"
  osascript -e 'quit app "Appdex"' 2>/dev/null || true
  rm -rf "$DEST"
  cp -R "$APP" "$DEST"
  echo "Installed $DEST"
fi
