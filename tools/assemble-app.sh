#!/bin/zsh
# Assemble a patched .app from an extracted original, a patched main binary
# and ZIRCON frameworks, for a device (re-signed ad hoc with the original
# entitlements, for TrollStore) or for the iOS Simulator (every Mach-O
# rewritten to the iOS Simulator platform; extensions removed).
#
# Usage: assemble-app.sh device|simulator <original.app> <patched-main-binary> <out-dir> <min-os> <framework-dir>...
# The original .app is only read.
set -euo pipefail
MODE=$1 SRC=$2 BIN=$3 OUT=$4 MINOS=$5; shift 5
NAME=${SRC:t}
[[ -d $SRC && -f $BIN ]] || { echo "missing input" >&2; exit 2; }
mkdir -p $OUT/Payload
APP=$OUT/Payload/$NAME
[[ -e $APP ]] && { echo "refusing to overwrite $APP" >&2; exit 2; }
ditto $SRC $APP && chmod -R u+w $APP
EXE=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' $APP/Info.plist)
ENT=$OUT/main-entitlements.plist
codesign -d --entitlements :- $SRC/$EXE > $ENT 2>/dev/null || true
cp $BIN $APP/$EXE
for fw in "$@"; do ditto $fw $APP/Frameworks/${fw:t}; done
/usr/libexec/PlistBuddy -c "Set :MinimumOSVersion $MINOS" $APP/Info.plist

machos() { find $APP -type f -print0 | xargs -0 file | grep 'Mach-O' | grep -v '(for architecture' | cut -d: -f1 | sort -u; }
if [[ $MODE == simulator ]]; then
  rm -rf $APP/PlugIns $APP/Watch $APP/_CodeSignature
  SDKV=$(xcrun --sdk iphonesimulator --show-sdk-version)
  for f in ${(f)"$(machos)"}; do
    if xcrun vtool -show-build $f 2>/dev/null | grep -Eq 'platform IOS$|LC_VERSION_MIN_IPHONEOS'; then
      xcrun vtool -set-build-version iossim $MINOS $SDKV -replace -output $f.sim $f && mv $f.sim $f
    fi
  done
fi
# Sign inside-out: nested frameworks/dylibs first, the main executable last.
for f in ${(f)"$(machos | grep -v "^$APP/$EXE\$" | awk '{print length, $0}' | sort -rn | cut -d' ' -f2-)"}; do
  codesign -f -s - $f 2>/dev/null || echo "note: not signable on its own: ${f#$APP/}"
done
for fw in $APP/Frameworks/*.framework(N); do codesign -f -s - $fw; done
# Extensions keep their own entitlements (app groups, keychain), read from the original bundle.
for ex in $APP/PlugIns/*.appex(N) $APP/Extensions/*.appex(N); do
  rel=${ex#$APP/}; xent=$OUT/${${rel//\//-}%.appex}-entitlements.plist
  xexe=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' $ex/Info.plist)
  codesign -d --entitlements :- $SRC/$rel/$xexe > $xent 2>/dev/null || true
  if [[ $MODE == device && -s $xent ]]; then codesign -f -s - --entitlements $xent $ex; else codesign -f -s - $ex; fi
done
if [[ $MODE == device && -s $ENT ]]; then
  codesign -f -s - --entitlements $ENT $APP
else
  codesign -f -s - $APP
fi
echo "assembled $APP"
