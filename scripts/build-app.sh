#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."

# Optional cross-compile, e.g. TRIPLE=x86_64-apple-macosx13.0 ./scripts/build-app.sh
TRIPLE="${TRIPLE:-}"
BUILD_ARGS=(-c release)
APP_NAME="v4v-clipboard"
if [[ -n "$TRIPLE" ]]; then
  BUILD_ARGS+=(--triple "$TRIPLE")
  if [[ "$TRIPLE" == *x86_64* ]]; then
    APP_NAME="v4v-clipboard-intel"
  fi
fi

swift build "${BUILD_ARGS[@]}"
BIN="$(swift build "${BUILD_ARGS[@]}" --show-bin-path)/V4VClipboard"
APP="build/$APP_NAME.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/V4VClipboard"
cp "AppBundle/Info.plist" "$APP/Contents/Info.plist"
cp "AppBundle/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
chmod +x "$APP/Contents/MacOS/V4VClipboard"
codesign --force --sign - --identifier "com.bol.v4vclipboard" "$APP"
# Launchpad was listing this build copy beside the installed app.
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
"$LSREGISTER" -u "$PWD/$APP" >/dev/null 2>&1 || true
echo "Built $APP"
