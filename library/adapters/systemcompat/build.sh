#!/bin/zsh
# Build ZirconSystemCompat.framework.  Usage: zsh build.sh [device|simulator]
set -euo pipefail
cd "${0:A:h}"
V=${1:-device}
case $V in
  device)    T=arm64-apple-ios16.1;           S=$(xcrun --sdk iphoneos --show-sdk-path) ;;
  simulator) T=arm64-apple-ios16.1-simulator; S=$(xcrun --sdk iphonesimulator --show-sdk-path) ;;
  *) echo "usage: build.sh device|simulator" >&2; exit 2 ;;
esac
N=ZirconSystemCompat
O=build/$V/$N.framework; rm -rf build/$V; mkdir -p $O
# Frameworks are weak-linked: iOS 16 has all of them, and nothing here needs
# them to exist at load time on a future OS.
xcrun clang -target $T -isysroot $S -fobjc-arc -fmodules -O2 -fvisibility=hidden \
  -Wall -Wno-unguarded-availability-new -Wno-objc-property-implementation -Wno-objc-protocol-method-implementation \
  -dynamiclib -install_name @rpath/$N.framework/$N \
  -weak_framework UIKit -weak_framework AVFoundation -weak_framework AVFAudio -weak_framework AuthenticationServices \
  -weak_framework EventKit -weak_framework Network -weak_framework QuartzCore -weak_framework WebKit -weak_framework PhotosUI -weak_framework CoreSpotlight -weak_framework CoreML -weak_framework HealthKit \
  Sources/*.m -o $O/$N
cat > $O/Info.plist <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>org.zircon.$N</string>
<key>CFBundleExecutable</key><string>$N</string>
<key>CFBundlePackageType</key><string>FMWK</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>MinimumOSVersion</key><string>16.1</string>
</dict></plist>
PL
codesign -f -s - $O/$N 2>/dev/null
echo "built $O"
