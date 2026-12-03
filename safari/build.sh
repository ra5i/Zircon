#!/bin/zsh
# Build ZirconSafari.app with its Safari web extension.  Usage: zsh build.sh [device|simulator]
set -euo pipefail
cd "${0:A:h}"
V=${1:-device}
case $V in
  device)    T=arm64-apple-ios15.0;           SDK=iphoneos;        PLAT=iPhoneOS ;;
  simulator) T=arm64-apple-ios15.0-simulator; SDK=iphonesimulator; PLAT=iPhoneSimulator ;;
  *) echo "usage: build.sh device|simulator" >&2; exit 2 ;;
esac
S=$(xcrun --sdk $SDK --show-sdk-path)
B=build/$V; A=$B/ZirconSafari.app; X=$A/PlugIns/ZirconSafariExtension.appex
rm -rf $B; mkdir -p $X
xcrun --sdk $SDK swiftc -target $T -sdk $S -O -parse-as-library -module-name ZirconSafari App/*.swift -o $A/ZirconSafari
xcrun --sdk $SDK swiftc -target $T -sdk $S -O -parse-as-library -module-name ZirconSafariExtension \
  -Xlinker -e -Xlinker _NSExtensionMain -Xlinker -rpath -Xlinker @executable_path/../../Frameworks \
  Extension/*.swift -o $X/ZirconSafariExtension
sed "s/@PLATFORM@/$PLAT/" App/Info.plist > $A/Info.plist
sed "s/@PLATFORM@/$PLAT/" Extension/Info.plist > $X/Info.plist
cp -R Extension/Resources/. $X/
if [[ ${DIAG:-0} == 1 ]]; then   # development-only layout diagnostics; never released
  cp diag/*.js $X/rules/
  python3 -I tools/diag_manifest.py $X/manifest.json
fi
codesign -f -s - $X
codesign -f -s - $A
echo "built $A"
