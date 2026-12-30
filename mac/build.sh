#!/bin/sh
# Build "AR Desk.app" (Mac app + menu bar icon; streams your Mac to AR Desk on the iPhone and lets you choose what each card shows).
# Stable signature + bundle id so macOS keeps its Screen Recording permission across rebuilds.
set -e
cd "$(dirname "$0")"
APP="AR Desk.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -O -o "$APP/Contents/MacOS/ARDesk" main.swift ui.swift
cp notifs.sh AppIcon.icns "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>ca.zacfinkelstein.deskcast</string>
<key>CFBundleName</key><string>AR Desk</string>
<key>CFBundleExecutable</key><string>ARDesk</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>NSHighResolutionCapable</key><true/>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSScreenCaptureUsageDescription</key><string>AR Desk shows your Mac's screen on your cards.</string>
</dict></plist>
PL
~/Projects/letter-icons/glass/apply.sh "AR Desk" "$APP" "Apple Development" 2>/dev/null || codesign -f -s "Apple Development" "$APP" 2>/dev/null || codesign -f -s - "$APP"  # my layered icon if this Mac has it, then signs
# the phone and this Mac share a secret, so only your phone can connect
tok=~/.config/deskcast/token; [ -s "$tok" ] || { mkdir -p ~/.config/deskcast; (umask 077; openssl rand -hex 16 > "$tok"); }
[ -n "$NO_INSTALL" ] && exit
# install where Spotlight, Launchpad and the Dock find it; the login agent runs this copy
rm -rf "/Applications/$APP" && ditto "$APP" "/Applications/$APP"
launchctl kickstart -k gui/$(id -u)/com.zac.deskcast 2>/dev/null || open "/Applications/$APP"
