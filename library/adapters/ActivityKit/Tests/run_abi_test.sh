#!/bin/zsh
# ZIR-PATCH-0001 Step 2 ABI test: baseline (real ActivityKit) vs retargeted (adapter).
# Usage: zsh Tests/run_abi_test.sh <simulator-udid>
set -euo pipefail
HERE=${0:A:h}          # resolve before cd: $0 may be relative
cd "$HERE/.."
UDID=$1
REPO=${HERE:h:h:h:h}
PY=${ZIRCON_PYTHON:-python3}
SDK=$(xcrun --sdk iphonesimulator --show-sdk-path)
T=build/abitest; rm -rf $T; mkdir -p $T
zsh build.sh simulator >/dev/null

mkapp() {  # $1 = app dir
  mkdir -p $1/Frameworks
  cat > $1/Info.plist <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>org.zircon.abiclient</string>
<key>CFBundleExecutable</key><string>AbiClient</string>
<key>CFBundleName</key><string>AbiClient</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>MinimumOSVersion</key><string>16.2</string>
<key>NSSupportsLiveActivities</key><true/>
<key>UIDeviceFamily</key><array><integer>1</integer></array>
<key>UILaunchScreen</key><dict/>
</dict></plist>
PL
}

# Build the client once (deployment 16.2 => strong imports of the 16.2 API, like Instagram 412)
xcrun swiftc -target arm64-apple-ios16.2-simulator -sdk $SDK -O -o $T/AbiClient.bin \
  -Xlinker -rpath -Xlinker @executable_path/Frameworks Tests/AbiClient/main.swift 2> $T/compile.log \
  || { cat $T/compile.log; echo "ABI client failed to compile"; exit 1; }

# Baseline app
mkapp $T/base/AbiClient.app; cp $T/AbiClient.bin $T/base/AbiClient.app/AbiClient
codesign -f -s - $T/base/AbiClient.app

# Retargeted app: same binary, the nine imports pointed at the adapter
mkapp $T/patched/AbiClient.app
nm -m -u $T/AbiClient.bin | sed -nE 's/.*external ([^ ]+) \(from ActivityKit\).*/\1/p' \
  | grep -xF -f Tests/required_symbols.txt > $T/nine_in_client.txt \
  || { echo "ABI client imports none of the required symbols"; exit 1; }
echo "client imports $(wc -l < $T/nine_in_client.txt | tr -d ' ') of the 9 symbols"
$PY $REPO/core/zircon/import_retarget.py $T/AbiClient.bin $T/patched/AbiClient.app/AbiClient \
  --symbols-file $T/nine_in_client.txt --expect-lib /System/Library/Frameworks/ActivityKit.framework/ActivityKit \
  --mode retarget --install-name @rpath/ZirconActivityKitCompat.framework/ZirconActivityKitCompat \
  --manifest $T/retarget-manifest.json
chmod +x $T/patched/AbiClient.app/AbiClient
cp -R build/simulator/ZirconActivityKitCompat.framework $T/patched/AbiClient.app/Frameworks/
codesign -f -s - $T/patched/AbiClient.app/Frameworks/ZirconActivityKitCompat.framework
codesign -f -s - $T/patched/AbiClient.app

run() {  # $1 label, $2 app
  # A previous install may not exist; uninstall failure is expected then.
  xcrun simctl uninstall $UDID org.zircon.abiclient >/dev/null 2>&1 || true
  xcrun simctl install $UDID $2
  SIMCTL_CHILD_ZIRCON_ADAPTER_TRACE=1 xcrun simctl launch --console-pty --terminate-running-process $UDID org.zircon.abiclient \
    > $T/$1.log 2>&1 &
  local pid=$!
  for i in {1..60}; do grep -q "ZTEST DONE" $T/$1.log 2>/dev/null && break; sleep 0.5; done
  kill $pid 2>/dev/null || true   # the launch may already have exited
  echo "== $1"; grep -E 'ZTEST|zircon-activitykit|dyld|Symbol' $T/$1.log | tr -d '\r'
}
run baseline $T/base/AbiClient.app
run patched  $T/patched/AbiClient.app
