#!/bin/zsh
# Build ZirconLibcxxCompat.framework.  Usage: zsh build.sh [device|simulator|host]
set -euo pipefail
cd "${0:A:h}"
V=${1:-device}
case $V in
  device)    T=arm64-apple-ios16.1;           S=$(xcrun --sdk iphoneos --show-sdk-path) ;;
  simulator) T=arm64-apple-ios16.1-simulator; S=$(xcrun --sdk iphonesimulator --show-sdk-path) ;;
  host)      T=arm64-apple-macos13;           S=$(xcrun --sdk macosx --show-sdk-path) ;;
esac
O=build/$V/ZirconLibcxxCompat.framework; rm -rf build/$V; mkdir -p $O
xcrun clang -target $T -isysroot $S -O2 -fvisibility=hidden -dynamiclib \
  -install_name @rpath/ZirconLibcxxCompat.framework/ZirconLibcxxCompat \
  -o $O/ZirconLibcxxCompat Sources/verbose_abort.c
cat > $O/Info.plist <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>org.zircon.ZirconLibcxxCompat</string>
<key>CFBundleExecutable</key><string>ZirconLibcxxCompat</string>
<key>CFBundlePackageType</key><string>FMWK</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>MinimumOSVersion</key><string>16.1</string>
</dict></plist>
PL
codesign -f -s - $O/ZirconLibcxxCompat
echo "built $O"
