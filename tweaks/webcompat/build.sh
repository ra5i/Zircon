#!/bin/zsh
# Build ZirconWebCompat.
#   zsh build.sh device      -> build/device/ZirconWebCompat.dylib (arm64 + arm64e, ad-hoc signed)
#   zsh build.sh simulator   -> build/simulator/ZirconWebCompat.dylib (for the WebKit test)
#   zsh build.sh deb         -> build/deb/org.zircon.webcompat_<ver>_iphoneos-arm64.deb (rootless)
set -euo pipefail
cd "${0:A:h}"
VERSION=0.1.0
V=${1:-device}

gen_js() {   # embed polyfills/es2024.js as a C byte array
  mkdir -p build
  { echo "const char zircon_webcompat_js[] = {"
    xxd -i < polyfills/es2024.js
    echo ", 0x00 };"
    echo "const unsigned long zircon_webcompat_js_len = sizeof(zircon_webcompat_js) - 1;"
  } > build/polyfills.c
}

compile() {  # $1 target triple, $2 sdk, $3 output
  xcrun clang -target $1 -isysroot $(xcrun --sdk $2 --show-sdk-path) -O2 -fobjc-arc -dynamiclib \
    -framework Foundation -framework WebKit -install_name @rpath/ZirconWebCompat.dylib \
    -o $3 Sources/ZirconWebCompat.m build/polyfills.c
}

case $V in
  device)
    gen_js; mkdir -p build/device
    compile arm64-apple-ios15.0  iphoneos build/device/arm64.dylib
    compile arm64e-apple-ios15.0 iphoneos build/device/arm64e.dylib
    lipo -create build/device/arm64.dylib build/device/arm64e.dylib -output build/device/ZirconWebCompat.dylib
    rm build/device/arm64.dylib build/device/arm64e.dylib
    ldid -S build/device/ZirconWebCompat.dylib
    echo "built build/device/ZirconWebCompat.dylib ($(lipo -archs build/device/ZirconWebCompat.dylib))" ;;
  simulator)
    gen_js; mkdir -p build/simulator
    compile arm64-apple-ios15.0-simulator iphonesimulator build/simulator/ZirconWebCompat.dylib
    codesign -f -s - build/simulator/ZirconWebCompat.dylib
    echo "built build/simulator/ZirconWebCompat.dylib" ;;
  deb)
    zsh build.sh device
    R=build/deb/root; rm -rf build/deb; mkdir -p $R/DEBIAN $R/var/jb/Library/MobileSubstrate/DynamicLibraries
    cp build/device/ZirconWebCompat.dylib $R/var/jb/Library/MobileSubstrate/DynamicLibraries/
    cp packaging/ZirconWebCompat.plist $R/var/jb/Library/MobileSubstrate/DynamicLibraries/
    sed "s/@VERSION@/$VERSION/" packaging/control > $R/DEBIAN/control
    SIZE=$(du -sk $R/var | cut -f1); echo "Installed-Size: $SIZE" >> $R/DEBIAN/control
    chmod 0755 $R/DEBIAN; find $R/var -type d -exec chmod 0755 {} +; find $R/var -type f -exec chmod 0644 {} +
    chmod 0755 $R/var/jb/Library/MobileSubstrate/DynamicLibraries/ZirconWebCompat.dylib
    OUT=build/deb/org.zircon.webcompat_${VERSION}_iphoneos-arm64.deb
    dpkg-deb -Zxz --root-owner-group -b $R $OUT
    echo "built $OUT" ;;
  *) echo "usage: build.sh device|simulator|deb" >&2; exit 2 ;;
esac
