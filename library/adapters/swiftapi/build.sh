#!/bin/zsh
# Build ZirconSwiftAPICompat.framework.  Usage: zsh build.sh [device|simulator]
set -euo pipefail
cd "${0:A:h}"
V=${1:-device}
case $V in
  device)    T=arm64-apple-ios16.1;           S=$(xcrun --sdk iphoneos --show-sdk-path) ;;
  simulator) T=arm64-apple-ios16.1-simulator; S=$(xcrun --sdk iphonesimulator --show-sdk-path) ;;
  *) echo "usage: build.sh device|simulator" >&2; exit 2 ;;
esac
N=ZirconSwiftAPICompat
B=build/$V; O=$B/$N.framework; rm -rf $B; mkdir -p $O $B/obj $B/mods
typeset -A EXTRA
EXTRA[ZRSynchronization]=""
for M in ZRFoundation ZRDeveloperToolsSupport ZRConcurrency ZRDispatch ZRStringProcessing ZRWidgetKit ZRObservation ZRSynchronization ZRSwiftUI ZRUIKit ZRCharts ZRAuthSwiftUI ZRAccessibility; do
  xcrun swiftc -target $T -sdk $S -O -parse-as-library -enable-library-evolution -module-name $M \
    -emit-object -wmo ${=EXTRA[$M]:-} -I $B/mods -emit-module -emit-module-path $B/mods/$M.swiftmodule \
    Sources/$M/*.swift -o $B/obj/$M.o
done
xcrun clang -target $T -isysroot $S -O2 -c Sources/C/unimplemented.c -o $B/obj/unimplemented.o
xcrun clang -target $T -isysroot $S -O2 -c Sources/C/swiftui_init.c -o $B/obj/swiftui_init.o
LINK=(-target $T -isysroot $S -dynamiclib -install_name @rpath/$N.framework/$N -L$S/usr/lib/swift -Wl,-rpath,/usr/lib/swift
      -weak_framework SwiftUI -weak_framework Charts -weak_framework WidgetKit)
# 1. link without aliases to learn our exported names
xcrun clang $LINK $B/obj/*.o -o $B/probe.dylib
nm -gU $B/probe.dylib | awk '{print $3}' > $B/probe.exports
# 2. compute aliases and stubs
python3 -I aliases.py $B/probe.exports targets.txt $B/gen $B/probe.dylib
xcrun clang -target $T -isysroot $S -c $B/gen/stubs.s -o $B/obj/stubs.o
ALIAS=(); while read ours apple; do ALIAS+=(-Wl,-alias,$ours,$apple); done < $B/gen/aliases.txt
xcrun clang $LINK "${ALIAS[@]}" $B/obj/*.o -o $O/$N
rm $B/probe.dylib
cat > $O/Info.plist <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>org.zircon.$N</string>
<key>CFBundleExecutable</key><string>$N</string>
<key>CFBundlePackageType</key><string>FMWK</string>
<key>CFBundleShortVersionString</key><string>0.2.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>MinimumOSVersion</key><string>16.1</string>
</dict></plist>
PL
codesign -f -s - $O/$N 2>/dev/null
# A ViewModifier whose body applies itself again nests without end and overflows the stack at
# run time (0.0.2's hover effect did). Its type then appears as ModifiedContent<_ViewModifier_Content<X>, X>.
SELF=$(nm $O/$N | awk '{print $NF}' | xcrun swift-demangle --simplified \
  | grep -oE "ModifiedContent<_ViewModifier_Content<[A-Za-z0-9_.]+>, [A-Za-z0-9_.]+>" | awk -F'[<>, ]+' '$3==$4' | sort -u)
if [[ -n $SELF ]]; then echo "error: view modifier applies itself in its body: $SELF" >&2; exit 1; fi
echo "built $O"
