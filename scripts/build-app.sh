#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release
BIN="$(swift build -c release --show-bin-path)/SimpleClipboard"
APP="build/Simple Clipboard.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/SimpleClipboard"
cp "AppBundle/Info.plist" "$APP/Contents/Info.plist"
cp "AppBundle/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
chmod +x "$APP/Contents/MacOS/SimpleClipboard"
codesign --force --sign - --identifier "com.bol.simpleclipboard" "$APP"
# Launchpad was listing this build copy beside the installed app.
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
"$LSREGISTER" -u "$PWD/$APP" >/dev/null 2>&1 || true
echo "Built $APP"
