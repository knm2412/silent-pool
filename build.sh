#!/bin/sh
# Builds "build/Silent Pool.app". Needs only the Xcode Command Line Tools.
set -e
cd "$(dirname "$0")"
swift build -c release --product BreakKing
BIN="$(swift build -c release --show-bin-path)/BreakKing"
APP="build/Silent Pool.app"
rm -rf "$APP" build/BreakKing.iconset; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/BreakKing"
strip -S -x "$APP/Contents/MacOS/BreakKing" 2>/dev/null; python3 -I tools/clean.py "$APP/Contents/MacOS/BreakKing" "$PWD"
cp -R Sources/BreakKing/Resources/Shaders.metal Sources/BreakKing/Resources/art "$APP/Contents/Resources/"
"$BIN" --icon build/BreakKing.iconset
iconutil -c icns build/BreakKing.iconset -o "$APP/Contents/Resources/BreakKing.icns"
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Silent Pool</string>
<key>CFBundleExecutable</key><string>BreakKing</string>
<key>CFBundleIdentifier</key><string>local.breakking.lab</string>
<key>CFBundleIconFile</key><string>BreakKing</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.7</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSApplicationCategoryType</key><string>public.app-category.sports-games</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSLocalNetworkUsageDescription</key><string>Silent Pool finds friends near you so you can play pool together.</string>
<key>NSBonjourServices</key><array><string>_breakking._tcp</string></array>
</dict></plist>
P
codesign --force -s - "$APP"
echo "Built $APP"
