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
# Xcode-equivalent bundle keys; pluginkit on device ignores bare bundles.
for P in $A/Info.plist $X/Info.plist; do
  plutil -insert CFBundleInfoDictionaryVersion -string 6.0 $P
  plutil -insert CFBundleDevelopmentRegion -string en $P
  plutil -insert DTPlatformName -string $SDK $P
  plutil -insert DTSDKName -string $SDK $P
done
ENT=$(mktemp -d)
for ID in org.zircon.safari org.zircon.safari.extension; do
  cat > $ENT/$ID.plist <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>application-identifier</key><string>ZIRCON0001.$ID</string>
<key>com.apple.developer.team-identifier</key><string>ZIRCON0001</string>
</dict></plist>
P
done
codesign -f -s - --entitlements $ENT/org.zircon.safari.extension.plist $X
codesign -f -s - --entitlements $ENT/org.zircon.safari.plist $A
rm -rf $ENT
echo "built $A"
