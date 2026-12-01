#!/bin/zsh
# Build ZirconSwiftRuntimeCompat.framework.  Usage: zsh build.sh [device|simulator|host]
set -euo pipefail
cd "${0:A:h}"
V=${1:-device}
case $V in
  device)    T=arm64-apple-ios16.1;           S=$(xcrun --sdk iphoneos --show-sdk-path) ;;
  simulator) T=arm64-apple-ios16.1-simulator; S=$(xcrun --sdk iphonesimulator --show-sdk-path) ;;
  host)      T=arm64-apple-macos13;           S=$(xcrun --sdk macosx --show-sdk-path) ;;
  *) echo "usage: build.sh device|simulator|host" >&2; exit 2 ;;
esac
O=build/$V/ZirconSwiftRuntimeCompat.framework; rm -rf build/$V; mkdir -p $O build/$V/obj
# ours -> exported Swift runtime name
ALIASES=(
  _zircon_conformsToProtocol2                             _swift_conformsToProtocol2
  _zircon_getOpaqueTypeMetadata2                          _swift_getOpaqueTypeMetadata2
  _zircon_getOpaqueTypeConformance2                       _swift_getOpaqueTypeConformance2
  _zircon_getTypeByMangledNameInContext2                  _swift_getTypeByMangledNameInContext2
  _zircon_getTypeByMangledNameInContextInMetadataState2   _swift_getTypeByMangledNameInContextInMetadataState2
  _zircon_retain_x8                                       _swift_retain_x8
  _zircon_release_x8                                      _swift_release_x8
  _zircon_willThrowTypedImpl                              _swift_willThrowTypedImpl
)
LINK=(); for ((i=1; i<=${#ALIASES[@]}; i+=2)); do LINK+=(-Wl,-alias,${ALIASES[i]},${ALIASES[i+1]}); done
xcrun clang -target $T -isysroot $S -c Sources/trampolines.s -o build/$V/obj/trampolines.o
xcrun clang -target $T -isysroot $S -O2 -fvisibility=hidden -c Sources/will_throw.c -o build/$V/obj/will_throw.o
xcrun clang -target $T -isysroot $S -dynamiclib \
  -install_name @rpath/ZirconSwiftRuntimeCompat.framework/ZirconSwiftRuntimeCompat \
  -L$S/usr/lib/swift -lswiftCore "${LINK[@]}" \
  -o $O/ZirconSwiftRuntimeCompat build/$V/obj/trampolines.o build/$V/obj/will_throw.o
cat > $O/Info.plist <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>org.zircon.ZirconSwiftRuntimeCompat</string>
<key>CFBundleExecutable</key><string>ZirconSwiftRuntimeCompat</string>
<key>CFBundlePackageType</key><string>FMWK</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>MinimumOSVersion</key><string>16.1</string>
</dict></plist>
PL
codesign -f -s - $O/ZirconSwiftRuntimeCompat
echo "built $O"
