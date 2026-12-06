#!/bin/zsh
# Build the rootless tweak .deb.  Usage: zsh tweak/build.sh
set -euo pipefail
cd "${0:A:h}"
R=../Extension/Resources/rules
V=0.1.0
O=build; rm -rf $O; mkdir -p $O
# One page-world script: host gate + converter + matchMedia wrapper + sheet fixer.
{
  echo '(function(){ var h = location.hostname;'
  echo 'if (!(h === "github.com" || h === "localhost" || h === "127.0.0.1")) return;'
  cat $R/range-media-convert.js $R/range-media-page.js
  # the extension injects the page scripts itself; here we already run in the page
  sed '/matchMedia() calls made by the page/,/^  }$/d' $R/range-media.js
  echo '})();'
} > $O/rules.js
python3 -I -c 'import sys,json;print("static const char kZirconRules[] = "+json.dumps(open(sys.argv[1]).read())+";")' $O/rules.js > $O/rules.h
S=$(xcrun --sdk iphoneos --show-sdk-path)
D=$O/deb/var/jb/Library/MobileSubstrate/DynamicLibraries
mkdir -p $D $O/deb/DEBIAN
xcrun --sdk iphoneos clang -target arm64-apple-ios15.0 -isysroot $S -fobjc-arc -O2 -dynamiclib \
  -I$O -framework Foundation -framework WebKit -install_name @rpath/ZirconSafari.dylib \
  Tweak.m -o $D/ZirconSafari.dylib
xcrun --sdk iphoneos clang -target arm64e-apple-ios15.0 -isysroot $S -fobjc-arc -O2 -dynamiclib \
  -I$O -framework Foundation -framework WebKit -install_name @rpath/ZirconSafari.dylib \
  Tweak.m -o $O/e.dylib
lipo -create $D/ZirconSafari.dylib $O/e.dylib -output $D/ZirconSafari.dylib
ldid -S $D/ZirconSafari.dylib
cp ZirconSafari.plist $D/
cat > $O/deb/DEBIAN/control <<C
Package: org.zircon.safari.tweak
Name: ZIRCON Safari
Version: $V
Architecture: iphoneos-arm64
Description: Media-query range syntax for Safari 16.0-16.3 (rule ZS-0001), scoped to listed sites.
Maintainer: ZIRCON
Author: ZIRCON
Section: Tweaks
Depends: mobilesubstrate | ellekit
C
dpkg-deb -Zxz --root-owner-group -b $O/deb $O/org.zircon.safari.tweak_${V}_iphoneos-arm64.deb
echo "built $O/org.zircon.safari.tweak_${V}_iphoneos-arm64.deb"
