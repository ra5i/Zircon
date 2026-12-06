#!/bin/zsh
# Build Zircon.app.  Usage: zsh app/build.sh device|simulator [out-dir]
set -euo pipefail
R=${0:A:h:h}
cd "${0:A:h}"
V=$(sed -n 's/^VERSION = "\(.*\)"/\1/p' $R/patcher/zircon)
case ${1:-device} in
  device)    T=arm64-apple-ios15.0;           SDK=iphoneos;        PLAT=iPhoneOS ;;
  simulator) T=arm64-apple-ios15.0-simulator; SDK=iphonesimulator; PLAT=iPhoneSimulator ;;
  *) echo "usage: build.sh device|simulator [out-dir]" >&2; exit 2 ;;
esac
OUT=${2:-build/${1:-device}}; A=$OUT/Zircon.app
rm -rf $A; mkdir -p $A
xcrun --sdk $SDK swiftc -target $T -sdk $(xcrun --sdk $SDK --show-sdk-path) -O -swift-version 5 \
  -parse-as-library -module-name Zircon Sources/*.swift -o $A/Zircon
sed -e "s/@VERSION@/$V/g" -e "s/@PLATFORM@/$PLAT/" -e "s/@SDK@/$SDK/" Resources/Info.plist > $A/Info.plist
plutil -lint -s $A/Info.plist
cp Resources/AppIcon*.png $A/
mkdir -p $A/Sounds && cp Resources/Sounds/*.wav $A/Sounds/
if [[ $SDK == iphoneos ]]; then
  ldid -SResources/entitlements.plist $A/Zircon
else
  codesign -f -s - $A
fi
echo $A
