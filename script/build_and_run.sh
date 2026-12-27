#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
[ "$(uname -s)" = Darwin ] || { echo "Dockit needs macOS 14+ and Xcode Command Line Tools." >&2; exit 1; }
MODE="${1:-run}"
APP="$PWD/dist/Dockit.app"
case "$MODE" in
  run|--package|--debug|--logs|--telemetry|--verify|--build) ;;
  *) echo "Usage: $0 [--build|--verify|--debug|--logs|--telemetry]" >&2; exit 2;;
esac
if [ "$MODE" != --build ] && [ "$MODE" != --package ]; then
  /usr/bin/osascript -e 'if application id "app.dockit.dock" is running then tell application id "app.dockit.dock" to quit' >/dev/null 2>&1 || true
fi

mkdir -p dist
STAGE="$(mktemp -d "$PWD/dist/.build.XXXXXX")"
C="$STAGE/Dockit.app/Contents"
mkdir -p "$C/MacOS" "$C/Resources/Web"
mkdir -p "$C/Helpers"
if [ "$MODE" = --package ]; then
  python3 script/build_idea.py
  for arch in arm64 x86_64; do
    swift build -c release --arch "$arch"
    BIN="$(swift build -c release --arch "$arch" --show-bin-path)"
    for tool in Dockit DockitTabs DockitHook; do
      cp "$BIN/$tool" "$STAGE/$tool-$arch"
    done
  done
  lipo -create "$STAGE/Dockit-arm64" "$STAGE/Dockit-x86_64" -output "$C/MacOS/Dockit"
  lipo -create "$STAGE/DockitTabs-arm64" "$STAGE/DockitTabs-x86_64" -output "$C/Helpers/DockitTabs"
  lipo -create "$STAGE/DockitHook-arm64" "$STAGE/DockitHook-x86_64" -output "$C/Helpers/DockitHook"
  cp dist/Dockit-IntelliJ.zip "$C/Resources/"
else
  swift build
  BIN="$(swift build --show-bin-path)"
  cp "$BIN/Dockit" "$C/MacOS/Dockit"
  cp "$BIN/DockitHook" "$C/Helpers/DockitHook"
  cp "$BIN/DockitTabs" "$C/Helpers/DockitTabs"
  if [ -f dist/Dockit-IntelliJ.zip ]; then cp dist/Dockit-IntelliJ.zip "$C/Resources/"; fi
fi
cp -R Extensions/Chrome "$C/Resources/"
mkdir -p "$STAGE/AppIcon.iconset"
swift script/icon.swift "$STAGE/AppIcon.iconset"
iconutil -c icns "$STAGE/AppIcon.iconset" -o "$C/Resources/AppIcon.icns"
cp -R Web/{index.html,css,js} "$C/Resources/Web/"
mkdir -p "$C/Resources/Web/assets"
cp Web/assets/{dockit.svg,cumulus.png,codex-app.png,idea.png,warp-app.png,sky.png} "$C/Resources/Web/assets/"
# The native bundle must never display a demonstration desktop or sample metrics.
/usr/bin/sed -i '' 's/<body>/<body class="native">/' "$C/Resources/Web/index.html"
cp THIRD_PARTY_NOTICES.md "$C/Resources/"
cat > "$C/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Dockit</string>
<key>CFBundleIdentifier</key><string>app.dockit.dock</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleName</key><string>Dockit</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.11.0</string>
<key>CFBundleVersion</key><string>12</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
<key>LSUIElement</key><true/>
<key>NSRemindersFullAccessUsageDescription</key><string>仅在本机显示未完成提醒的标题与到期时间。系统要求完全访问，Dockit 不修改提醒。</string>
<key>NSDownloadsFolderUsageDescription</key><string>点击下载图标时，在本机按加入日期显示最近五个文件名，便于在访达中定位。</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
/usr/bin/codesign --force --options runtime --sign - "$C/Helpers/DockitHook"
/usr/bin/codesign --force --options runtime --sign - "$C/Helpers/DockitTabs"
/usr/bin/codesign --force --options runtime --entitlements script/App.entitlements --sign - "$STAGE/Dockit.app"
/usr/bin/codesign --verify --deep --strict --verbose=2 "$STAGE/Dockit.app"
if [ -d "$APP" ]; then mv "$APP" "$STAGE/previous.app"; fi
mv "$STAGE/Dockit.app" "$APP"
# This private staging directory only holds the builder's intermediate files.
if [[ "$STAGE" == "$PWD"/dist/.build.* ]]; then /bin/rm -rf "$STAGE"; fi
case "$MODE" in
  --package)
    for tool in "$APP/Contents/MacOS/Dockit" "$APP/Contents/Helpers/DockitTabs" "$APP/Contents/Helpers/DockitHook"; do
      lipo "$tool" -verify_arch arm64 x86_64
      lipo -info "$tool"
      codesign -dvv "$tool"
    done
    plutil -lint "$APP/Contents/Info.plist"
    plutil -extract NSRemindersFullAccessUsageDescription raw "$APP/Contents/Info.plist" >/dev/null
    # codesign -d prints a human-readable tree by default. Require an
    # XML plist and verify both slices of the shipped app against the source.
    for arch in arm64 x86_64; do
      codesign -d --arch "$arch" --entitlements - --xml "$APP" > "dist/$arch.entitlements"
      python3 - "$arch" <<'VERIFY_PLIST'
from pathlib import Path
import plistlib
import sys
expected = plistlib.loads(Path("script/App.entitlements").read_bytes())
assert expected == {"com.apple.security.personal-information.calendars": True}
actual = plistlib.loads(Path("dist", sys.argv[1] + ".entitlements").read_bytes())
assert actual == expected, actual
print("Verified app entitlements on", sys.argv[1])
VERIFY_PLIST
    done
    ditto -c -k --keepParent "$APP" dist/Dockit-0.11.0-universal.zip
    IMAGE="$(mktemp -d "$PWD/dist/.image.XXXXXX")"
    ditto "$APP" "$IMAGE/Dockit.app"
    ln -s /Applications "$IMAGE/Applications"
    if [ -f docs/INSTALL.md ]; then cp docs/INSTALL.md "$IMAGE/安装说明.txt"; fi
    hdiutil create -ov -format UDZO -volname "Dockit 0.11" -srcfolder "$IMAGE" dist/Dockit-0.11.0-universal.dmg
    hdiutil verify dist/Dockit-0.11.0-universal.dmg
    if [[ "$IMAGE" == "$PWD"/dist/.image.* ]]; then /bin/rm -rf "$IMAGE"; fi
    python3 script/export_local.py dist/Dockit-0.11.html
    (cd dist && shasum -a 256 Dockit-0.11.0-universal.{dmg,zip} Dockit-IntelliJ.zip Dockit-0.11.html > SHA256SUMS)
    ;;
  --build) echo "$APP";;
  --debug) lldb -- "$APP/Contents/MacOS/Dockit";;
  --logs|--telemetry) /usr/bin/open -n "$APP"; /usr/bin/log stream --info --style compact --predicate 'process == "Dockit"';;
  --verify) /usr/bin/open -n "$APP"; sleep 2; pgrep -x Dockit >/dev/null;;
  run) /usr/bin/open -n "$APP";;
esac
