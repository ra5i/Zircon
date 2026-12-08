#!/bin/zsh
# Build the patcher fixtures: Sample 1.0 (has a test profile) and its patched reference,
# Sample 1.1 (nothing to replace), Sample 1.2 (patched automatically) and Sample 1.3 (needs a symbol
# nothing provides on iOS 16: refused).
# Usage: zsh tests/fixtures/sample-app/build.sh [out-dir]
set -euo pipefail
R=${0:A:h:h:h:h}
OUT=${1:-build}; [[ $OUT = /* ]] || OUT=$PWD/$OUT
cd "${0:A:h}"
rm -rf $OUT; mkdir -p $OUT
plist() {  # plist <app-dir> <version>
  cat > $1/Info.plist <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Sample</string>
<key>CFBundleIdentifier</key><string>io.github.ra5i.zircon.sample</string>
<key>CFBundleName</key><string>Sample</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$2</string>
<key>CFBundleVersion</key><string>${2//./}</string>
<key>MinimumOSVersion</key><string>15.0</string>
</dict></plist>
P
}
app() {  # app <dir> <version> <marker>
  local A=$OUT/$1/Payload/Sample.app; mkdir -p $A
  sed "s/ZIRCON-FIXTURE-ORIGINAL/$3/" main.swift > $OUT/$1/main.swift
  xcrun --sdk iphoneos swiftc -target arm64-apple-ios15.0 -sdk $(xcrun --sdk iphoneos --show-sdk-path) -O \
    $OUT/$1/main.swift -o $A/Sample
  plist $A $2
  ldid -S $A/Sample
}
app original 1.0 ZIRCON-FIXTURE-ORIGINAL
app patched  1.0 ZIRCON-FIXTURE-PATCHED!
app newer    1.1 ZIRCON-FIXTURE-ORIGINAL
A=$OUT/auto/Payload/Sample.app; mkdir -p $A
xcrun --sdk iphoneos clang -target arm64-apple-ios15.0 -O abort.c -lc++ -o $A/Sample
plist $A 1.2; ldid -S $A/Sample
A=$OUT/missing/Payload/Sample.app; mkdir -p $A
xcrun --sdk iphoneos clang -target arm64-apple-ios17.4 -O missing.c -o $A/Sample
plist $A 1.3; ldid -S $A/Sample
FW=$R/library/adapters/libcxx/build/device/ZirconLibcxxCompat.framework
[[ -d $FW ]] || zsh $R/library/adapters/libcxx/build.sh device >/dev/null
mkdir -p $OUT/patched/Payload/Sample.app/Frameworks
ditto $FW $OUT/patched/Payload/Sample.app/Frameworks/ZirconLibcxxCompat.framework
(cd $OUT/original && zip -qry ../Sample-1.0.ipa Payload)
(cd $OUT/newer && zip -qry ../Sample-1.1.ipa Payload)
(cd $OUT/auto && zip -qry ../Sample-1.2.ipa Payload)
(cd $OUT/missing && zip -qry ../Sample-1.3.ipa Payload)
echo "built $OUT/Sample-1.0.ipa $OUT/Sample-1.1.ipa $OUT/Sample-1.2.ipa $OUT/Sample-1.3.ipa"
