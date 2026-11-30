#!/bin/sh
# build.sh: Launcher (Mantra).app from Sources/, swiftc straight (no Xcode on this Mac), signed "Mantra Apps"
# (MANTRA_MANIFEST mac-app-signing.md), installed in /Applications (swift-apps.md), then the running copy is quit and
# the new one started through its LaunchAgent (--login: no box, his focus stays where it is).
#   ./build.sh            build, install, relaunch
#   ./build.sh --no-run   build and install only
# The version is the one number in Sources/main.swift (whole numbers, versioning.md). v1-v3 were "Star Menu".
set -e
cd "$(dirname "$0")"
V=$(sed -n 's/^let VERSION = \([0-9]*\)/\1/p' Sources/main.swift)
NAME="Launcher (Mantra)"
BID=com.mantra.starlauncher
APP="build/$NAME.app"
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# NOT -parse-as-library: main.swift holds top-level code, which that flag forbids
swiftc -O -swift-version 5 -target arm64-apple-macosx14.0 -framework AppKit -framework Carbon \
    -o "$APP/Contents/MacOS/Launcher" Sources/*.swift
# the icon: six letters over one picture (MANTRA_MANIFEST six-letter-icon.md), made by STAR_SWIFT/icons6 (key launcher)
cp icon/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>$NAME</string>
<key>CFBundleDisplayName</key><string>$NAME</string>
<key>CFBundleIdentifier</key><string>$BID</string>
<key>CFBundleExecutable</key><string>Launcher</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$V</string>
<key>CFBundleVersion</key><string>$V</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><false/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PL
codesign --force -s "${SIGN:-Mantra Apps}" "$APP"
if [ -n "$NO_INSTALL" ]; then echo "built $APP (v$V)"; exit 0; fi
rm -rf "/Applications/$NAME.app"; cp -R "$APP" /Applications/
echo "built $APP (v$V), installed in /Applications"
[ "$1" = "--no-run" ] && exit 0

# the running copy: asked to quit (it has no window to press), old v1-v3 "Star Menu" copies politely; never killed
OLD=$(pgrep -f "/Contents/MacOS/(Launcher|Star Menu)( --login)?$" | tr '\n' ' ')
echo "old pid: ${OLD:-none}"
swift tools/relaunch.swift $BID || true
# at login, through launchd (the one app that starts by itself: it is the key that brings everything else back)
PL=~/Library/LaunchAgents/com.mantra.starmenu.plist
if ! cmp -s launchd/com.mantra.starmenu.plist "$PL"; then
    launchctl bootout gui/$(id -u)/com.mantra.starmenu 2>/dev/null || true
    cp launchd/com.mantra.starmenu.plist "$PL"
    launchctl bootstrap gui/$(id -u) "$PL"
else
    launchctl kickstart gui/$(id -u)/com.mantra.starmenu
fi
for i in 1 2 3 4 5 6 7 8 9 10; do NEW=$(pgrep -f "/Contents/MacOS/Launcher( --login)?$" | tr '\n' ' '); [ -n "$NEW" ] && break; sleep 0.5; done
echo "new pid: ${NEW:-none}"
