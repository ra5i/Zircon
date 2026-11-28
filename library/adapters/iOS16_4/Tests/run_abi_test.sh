#!/bin/zsh
# Usage: zsh Tests/run_abi_test.sh <simulator-udid>
set -euo pipefail
HERE=${0:A:h}          # resolve before cd: $0 may be relative
cd "$HERE/.."
UDID=$1; REPO=${HERE:h:h:h:h}; PY=${ZIRCON_PYTHON:-python3}
SDK=$(xcrun --sdk iphonesimulator --show-sdk-path); T=build/abitest; rm -rf $T; mkdir -p $T
zsh build.sh simulator >/dev/null
xcrun swiftc -target arm64-apple-ios16.4-simulator -sdk $SDK -O -o $T/AbiClient.bin -Xlinker -rpath -Xlinker @executable_path/Frameworks Tests/AbiClient/main.swift 2> $T/compile.log || { cat $T/compile.log; echo "ABI client failed to compile"; exit 1; }
mkapp() { mkdir -p $1/Frameworks; cat > $1/Info.plist <<PL
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>org.zircon.abi164</string><key>CFBundleExecutable</key><string>AbiClient</string>
<key>CFBundlePackageType</key><string>APPL</string><key>CFBundleVersion</key><string>1</string><key>MinimumOSVersion</key><string>16.4</string>
<key>UIDeviceFamily</key><array><integer>1</integer></array><key>UILaunchScreen</key><dict/></dict></plist>
PL
}
mkapp $T/base/AbiClient.app; cp $T/AbiClient.bin $T/base/AbiClient.app/AbiClient; codesign -f -s - $T/base/AbiClient.app
mkapp $T/patched/AbiClient.app
cut -f2 Tests/required_symbols.tsv > $T/need.txt
nm -m -u $T/AbiClient.bin | sed -nE 's/.*external ([^ ]+) \(from (SwiftUI|MediaAccessibility)\).*/\1\t\2/p' | grep -F -f $T/need.txt > $T/hit.tsv || { echo "ABI client imports none of the required symbols"; exit 1; }
echo "client imports $(wc -l < $T/hit.tsv | tr -d ' ') of the 13"
cp $T/AbiClient.bin $T/stage.bin
for lib in SwiftUI MediaAccessibility; do
  awk -F'\t' -v l=$lib '$2==l{print $1}' $T/hit.tsv > $T/s_$lib.txt
  [ -s $T/s_$lib.txt ] || continue
  libpath=/System/Library/Frameworks/$lib.framework/$lib
  $PY $REPO/core/zircon/import_retarget.py $T/stage.bin $T/stage2.bin --symbols-file $T/s_$lib.txt --expect-lib $libpath --mode retarget --install-name @rpath/ZirconiOS164Compat.framework/ZirconiOS164Compat
  mv $T/stage2.bin $T/stage.bin
done
mv $T/stage.bin $T/patched/AbiClient.app/AbiClient; chmod +x $T/patched/AbiClient.app/AbiClient
cp -R build/simulator/ZirconiOS164Compat.framework $T/patched/AbiClient.app/Frameworks/
codesign -f -s - $T/patched/AbiClient.app/Frameworks/ZirconiOS164Compat.framework; codesign -f -s - $T/patched/AbiClient.app
# A previous install may not exist (uninstall failure expected); the launch may already have exited (kill failure expected).
run() { xcrun simctl uninstall $UDID org.zircon.abi164 >/dev/null 2>&1 || true; xcrun simctl install $UDID $2
  xcrun simctl launch --console-pty --terminate-running-process $UDID org.zircon.abi164 > $T/$1.log 2>&1 & local pid=$!
  for i in {1..40}; do grep -q "ZTEST DONE" $T/$1.log 2>/dev/null && break; sleep 0.5; done; kill $pid 2>/dev/null || true
  echo "== $1"; grep -E 'ZTEST|Symbol|dyld|Terminating' $T/$1.log | tr -d '\r'; }
run baseline $T/base/AbiClient.app
run patched $T/patched/AbiClient.app
