#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
[ "$(uname -s)" = Darwin ] || { echo "Dockit needs macOS 14+ and Xcode Command Line Tools." >&2; exit 1; }
MODE="${1:-run}"
APP="$PWD/dist/Dockit.app"
case "$MODE" in
  run|--debug|--logs|--telemetry|--verify|--build) ;;
  *) echo "Usage: $0 [--build|--verify|--debug|--logs|--telemetry]" >&2; exit 2;;
esac
if [ "$MODE" != --build ]; then
  /usr/bin/osascript -e 'if application id "app.dockit.dock" is running then tell application id "app.dockit.dock" to quit' >/dev/null 2>&1 || true
fi
swift build --product Dockit
BIN="$(swift build --show-bin-path)"
mkdir -p dist
STAGE="$(mktemp -d "$PWD/dist/.build.XXXXXX")"
C="$STAGE/Dockit.app/Contents"
mkdir -p "$C/MacOS" "$C/Resources/Web"
cp "$BIN/Dockit" "$C/MacOS/Dockit"
cp -R Web/{index.html,css,js} "$C/Resources/Web/"
mkdir -p "$C/Resources/Web/assets"
cp Web/assets/{dockit.svg,cumulus.png,codex-app.png,idea.png,sky.png} "$C/Resources/Web/assets/"
# The native bundle must never display a demonstration desktop or sample metrics.
/usr/bin/sed -i '' 's/<body>/<body class="native">/' "$C/Resources/Web/index.html"
cp THIRD_PARTY_NOTICES.md "$C/Resources/"
cat > "$C/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Dockit</string>
<key>CFBundleIdentifier</key><string>app.dockit.dock</string>
<key>CFBundleName</key><string>Dockit</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.7.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
<key>LSUIElement</key><true/>
<key>NSDownloadsFolderUsageDescription</key><string>点击下载图标时，在本机按加入日期显示最近五个文件名，便于在访达中定位。</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
/usr/bin/codesign --force --sign - "$STAGE/Dockit.app"
if [ -d "$APP" ]; then mv "$APP" "$STAGE/previous.app"; fi
mv "$STAGE/Dockit.app" "$APP"
# Only discard this builder's prior staging contents.
if [ -d "$STAGE/previous.app" ]; then /bin/rm -rf "$STAGE/previous.app"; fi
rmdir "$STAGE"
case "$MODE" in
  --build) echo "$APP";;
  --debug) lldb -- "$APP/Contents/MacOS/Dockit";;
  --logs|--telemetry) /usr/bin/open -n "$APP"; /usr/bin/log stream --info --style compact --predicate 'process == "Dockit"';;
  --verify) /usr/bin/open -n "$APP"; sleep 2; pgrep -x Dockit >/dev/null;;
  run) /usr/bin/open -n "$APP";;
esac
