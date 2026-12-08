#!/bin/zsh
# Build the Failure fixture for the iOS Simulator, as an iOS 18 app. Usage: build.sh <out-dir>
# Then patch it with Zircon and run it on an iOS 16 simulator: it prints FIXTURE OK.
set -euo pipefail
OUT=$1; APP=$OUT/Fixture.app
mkdir -p $APP
xcrun -sdk iphonesimulator swiftc -target arm64-apple-ios18.0-simulator -Onone -Xlinker -headerpad -Xlinker 0x1000 -Xlinker -rpath -Xlinker @executable_path/Frameworks -o $APP/Fixture ${0:A:h}/main.swift
cat > $APP/Info.plist <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>org.zircon.fixture.failure</string>
<key>CFBundleExecutable</key><string>Fixture</string>
<key>CFBundleName</key><string>Fixture</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>MinimumOSVersion</key><string>18.0</string>
<key>LSRequiresIPhoneOS</key><true/>
<key>UIDeviceFamily</key><array><integer>1</integer></array>
</dict></plist>
PL
codesign -f -s - $APP
echo "built $APP"
