#!/bin/bash
# Builds MeetingAlarm.app, signs it for this Mac only, installs to ~/Applications.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
APP=build/MeetingAlarm.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/MeetingAlarm "$APP/Contents/MacOS/"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>local.meetingalarm</string>
  <key>CFBundleName</key><string>MeetingAlarm</string>
  <key>CFBundleDisplayName</key><string>Meeting Alarm</string>
  <key>CFBundleExecutable</key><string>MeetingAlarm</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSCalendarsFullAccessUsageDescription</key><string>Meeting Alarm reads your calendar to alert you before meetings.</string>
  <key>NSCalendarsUsageDescription</key><string>Meeting Alarm reads your calendar to alert you before meetings.</string>
</dict>
</plist>
PLIST
codesign --force --sign - --identifier local.meetingalarm "$APP"
mkdir -p ~/Applications
pkill -x MeetingAlarm || true
rm -rf ~/Applications/MeetingAlarm.app
cp -R "$APP" ~/Applications/
echo "Installed ~/Applications/MeetingAlarm.app"
