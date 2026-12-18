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
  # Match the installed app only, not a debug build or a `--search` run.
  INSTALLED="^$DEST/Contents/MacOS/Appdex"
  WAS_RUNNING=$(pgrep -f "$INSTALLED" >/dev/null && echo 1 || echo 0)

  # Stage the copy first, so a failed copy never leaves nothing installed.
  rm -rf "$DEST.new"
  cp -R "$APP" "$DEST.new"

  # `quit` returns before the app exits; relaunching while it's still shutting
  # down is ignored by LaunchServices, leaving Appdex (and its hotkey) gone.
  if [[ "$WAS_RUNNING" == 1 ]]; then
    osascript -e 'quit app id "com.lecstor.appdex"' 2>/dev/null || true
    for _ in $(seq 1 50); do pgrep -f "$INSTALLED" >/dev/null || break; sleep 0.1; done
    if pgrep -f "$INSTALLED" >/dev/null; then
      echo "Appdex didn't quit; stopping it" >&2
      pkill -f "$INSTALLED" || true
      sleep 0.5
    fi
  fi

  rm -rf "$DEST.old"
  if [[ -e "$DEST" ]]; then mv "$DEST" "$DEST.old"; fi
  mv "$DEST.new" "$DEST"
  rm -rf "$DEST.old"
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
