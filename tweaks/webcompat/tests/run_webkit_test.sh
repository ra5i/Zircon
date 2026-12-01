#!/bin/zsh
# Usage: zsh tests/run_webkit_test.sh <simulator-udid>
set -euo pipefail
HERE=${0:A:h}; cd $HERE/..
UDID=$1
zsh build.sh simulator >/dev/null
T=build/webkittest; rm -rf $T; mkdir -p $T/WebCompatTest.app
SDK=$(xcrun --sdk iphonesimulator --show-sdk-path)
xcrun clang -target arm64-apple-ios15.0-simulator -isysroot $SDK -fobjc-arc -framework UIKit -framework WebKit -framework CoreGraphics \
  -o $T/WebCompatTest.app/WebCompatTest tests/WebKitTest/main.m 2> $T/compile.log || { cat $T/compile.log; exit 1; }
cat > $T/WebCompatTest.app/Info.plist <<PL
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>org.zircon.webcompattest</string>
<key>CFBundleExecutable</key><string>WebCompatTest</string><key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string><key>MinimumOSVersion</key><string>15.0</string>
<key>UIDeviceFamily</key><array><integer>1</integer></array><key>UILaunchScreen</key><dict/></dict></plist>
PL
mkdir -p $T/inputs && cp polyfills/es2024.js tests/cases.js $T/inputs/
codesign -f -s - $T/WebCompatTest.app
# A previous install may not exist (uninstall failure expected).
xcrun simctl uninstall $UDID org.zircon.webcompattest >/dev/null 2>&1 || true
xcrun simctl install $UDID $T/WebCompatTest.app
SIMCTL_CHILD_DYLD_INSERT_LIBRARIES=$PWD/build/simulator/ZirconWebCompat.dylib \
SIMCTL_CHILD_ZIRCON_TEST_DIR=$PWD/build/webkittest/inputs \
  xcrun simctl launch --console-pty --terminate-running-process $UDID org.zircon.webcompattest > $T/run.log 2>&1 &
pid=$!
for i in {1..60}; do grep -q "ZTEST DONE" $T/run.log 2>/dev/null && break; sleep 0.5; done
kill $pid 2>/dev/null || true   # the launch may already have exited
grep '^ZTEST' $T/run.log | tr -d '\r'
grep -q 'ZTEST DONE' $T/run.log
