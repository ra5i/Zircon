#!/bin/zsh
# Build the Other Tweaks packages. Each package is built only when it has a working payload.
#   zsh othertweaks/build-packages.sh [rc|mac|win|zip|rapidshots|zai|safari|all] [rootless|rootful|roothide|all]
# Output: othertweaks/build/debs/ and othertweaks/build/mac/  (git-ignored)
set -euo pipefail
R=${0:A:h}; cd $R
WHAT=${1:-all}; SCHEMES=${2:-all}
[[ $SCHEMES == all ]] && SCHEMES=(rootless rootful roothide) || SCHEMES=($SCHEMES)
OUT=$R/build/debs; mkdir -p $OUT
V=0.0.1
ARCHS=(-arch arm64 -arch arm64e)
MACV=0.1.1
RCV=0.1.1
WINV=0.1.1

# Homebrew ldid 2.1.5 links libplist-2.0.4, which a libplist upgrade removes. Use the older
# keg if it is still installed rather than changing Homebrew.
if ! ldid -e /usr/bin/true >/dev/null 2>&1; then
  for d in /opt/homebrew/Cellar/libplist/*/lib(N); do
    [[ -e $d/libplist-2.0.4.dylib ]] && export DYLD_LIBRARY_PATH=$d && break
  done
  ldid -e /usr/bin/true >/dev/null 2>&1 || { echo "ldid does not run (libplist); reinstall ldid" >&2; exit 1; }
fi

untested() { [[ $1 == roothide ]] && return; echo " Not yet tested on $1 devices."; }

port() {  # scheme stage: point the roothide-style scripts and launch job at rootless or rootful paths
  [[ $1 == roothide ]] && return 0
  local pre=; [[ $1 == rootless ]] && pre=/var/jb
  local f
  for f in $2/DEBIAN/{postinst,prerm,postrm}(N) $2/$PREFIX/usr/libexec/zircon-rcd-launch(N) $2/$PREFIX/usr/bin/zircon-rcctl(N); do
    perl -0pi -e "s|\A#!/bin/sh\n|#!$pre/bin/sh\ncommand -v jbroot >/dev/null 2>&1 \|\| jbroot() { printf %s \"$pre\\\$1\"; }\n|" $f
  done
  for f in $2/$PREFIX/Library/LaunchDaemons/*.plist(N); do
    [[ -n $pre ]] && perl -pi -e "s|<string>/bin/sh</string>|<string>$pre/bin/sh</string>|; s|<string>/usr/libexec/|<string>$pre/usr/libexec/|" $f
  done
  return 0
}

dylib() {  # scheme installed-dylib: rootless and rootful load it by its real path, with no roothide patch link
  [[ $1 == roothide ]] && return 0
  local pre=; [[ $1 == rootless ]] && pre=/var/jb
  install_name_tool -id $pre/Library/MobileSubstrate/DynamicLibraries/${2:t} $2
  ldid -S $2
  rm -f $2.roothidepatch
}

scheme_paths() {  # sets PREFIX (inside the stage) and ARCH for a packaging scheme
  case $1 in
    rootless) PREFIX=var/jb; ARCH=iphoneos-arm64 ;;
    rootful)  PREFIX=;       ARCH=iphoneos-arm ;;
    roothide) PREFIX=;       ARCH=iphoneos-arm64e ;;
    *) echo "scheme must be rootless, rootful or roothide" >&2; exit 2 ;;
  esac
}

build_rc() {
  local B=$R/build/rc; mkdir -p $B
  local P=remote/phone
  local EPOCH=$(git -C $R log -1 --format=%ct -- $P 2>/dev/null); EPOCH=${EPOCH:-0}
  xcrun -sdk iphoneos clang $ARCHS -miphoneos-version-min=15.0 -Wall -O2 -fobjc-arc \
    -framework Foundation -framework AVFoundation -framework AudioToolbox -framework CoreFoundation -framework IOSurface -framework VideoToolbox -framework CoreMedia -framework CoreVideo \
    $B/QuartzCorePrivate.tbd -o $B/zircon-rcd $P/rcd.c $P/hid.c $P/wire.c $P/air.c $P/snd.m
  ldid -S$P/rcd.entitlements $B/zircon-rcd
  local APP=$B/ZirconRC.app; [[ -e $APP ]] && mv $APP $B/.prev-app-$(date +%s)
  mkdir -p $APP
  xcrun -sdk iphoneos clang $ARCHS -miphoneos-version-min=15.0 -O2 -Wall -fobjc-arc -framework UIKit -framework Foundation -framework QuartzCore -framework CoreGraphics \
    -o $APP/ZirconRC $P/app/main.m
  xcrun actool $P/app/Assets.xcassets --compile $APP --platform iphoneos --minimum-deployment-target 15.0 \
    --app-icon AppIcon --output-partial-info-plist $B/app-icon.plist >/dev/null
  cp $P/app/Info.plist $APP/Info.plist
  ldid -S$P/app/app.entitlements $APP/ZirconRC
  for s in $SCHEMES; do
    scheme_paths $s
    local ST=$B/stage-$s-$(date +%s)
    mkdir -p $ST/DEBIAN $ST/$PREFIX/usr/bin $ST/$PREFIX/Library/LaunchDaemons $ST/$PREFIX/Applications
    install -m 755 $B/zircon-rcd $ST/$PREFIX/usr/bin/zircon-rcd
    install -m 755 $P/rcctl.sh $ST/$PREFIX/usr/bin/zircon-rcctl
    mkdir -p $ST/$PREFIX/usr/libexec && install -m 755 $P/rcd-launch.sh $ST/$PREFIX/usr/libexec/zircon-rcd-launch
    install -m 644 $P/com.ra5i.zircon-rcd.plist $ST/$PREFIX/Library/LaunchDaemons/
    ditto $APP $ST/$PREFIX/Applications/ZirconRC.app
    for f in postinst prerm postrm; do install -m 755 $P/debian/$f $ST/DEBIAN/$f; done
    port $s $ST
    cat > $ST/DEBIAN/control <<C
Package: com.ra5i.zircon-rc
Name: Zircon RC
Version: $RCV
Architecture: $ARCH
Description: Mirror and control this iPhone from a paired Mac or Windows PC over USB or Wi-Fi. Open the app and tap Host for Wi-Fi.$(untested $s)
Maintainer: ra5i
Author: ra5i
Section: Zircon Tweaks
Depends: firmware (>= 16.0)
Homepage: https://github.com/ra5i/Zircon
C
    find $ST -exec touch -h -t $(date -r $EPOCH +%Y%m%d%H%M.%S) {} +
    SOURCE_DATE_EPOCH=$EPOCH dpkg-deb -Zxz --root-owner-group -b $ST $OUT/com.ra5i.zircon-rc_${RCV}_$ARCH.deb >/dev/null
    mv $ST $B/.prev-${ST:t}
    echo $OUT/com.ra5i.zircon-rc_${RCV}_$ARCH.deb
  done
}

build_mac() {
  # Zircon RC for the Mac: the app, plus the Zircon RC Helper (`zircon-rc setup`, /usr/bin/python3),
  # which sets up the USB SSH key the app uses once for pairing.
  local M=$R/build/mac; mkdir -p $M
  zsh remote/mac-app/build-app.sh >/dev/null
  local N=Zircon-RC-$MACV; local ST=$M/stage-$(date +%s); mkdir -p $ST/$N/helper/zremote
  ditto "$M/Zircon RC.app" "$ST/$N/Zircon RC.app"
  cp remote/mac/zremote/*.py $ST/$N/helper/zremote/
  cat > $ST/$N/helper/zircon-rc <<'S'
#!/bin/sh
# Zircon RC Helper. Usage: ./zircon-rc setup | doctor | devices | ssh [command]
cd "$(dirname "$0")" && exec /usr/bin/python3 -m zremote "$@"
S
  chmod 755 $ST/$N/helper/zircon-rc
  cp remote/RELEASE-README.md $ST/$N/README.md
  cp remote/PROTOCOL.md $ST/$N/PROTOCOL.md
  rm -f $M/$N.zip
  (cd $ST && ditto -c -k --norsrc --noextattr --noqtn --keepParent $N $M/$N.zip)
  mv $ST $M/.prev-${ST:t}
  echo $M/$N.zip
}

build_win() {
  local W=$R/build/win; mkdir -p $W
  zsh remote/win/build.sh $W
  local N=Zircon-RC-Windows-$WINV; local ST=$W/stage-$(date +%s); mkdir -p $ST/$N
  cp "$W/Zircon RC.exe" remote/win/README.md $ST/$N/
  mkdir -p "$ST/$N/32-bit"; cp "$W/i686/Zircon RC.exe" "$ST/$N/32-bit/"
  rm -f $W/$N.zip
  (cd $ST && zip -qrX $W/$N.zip $N)
  mv $ST $W/.prev-${ST:t}
  echo $W/$N.zip
}

build_zip() {
  # One download for both computers: Zircon RC/Mac and Zircon RC/Windows.
  local B=$R/build/zip; mkdir -p $B
  local N="Zircon RC $RCV"; local ST=$B/stage-$(date +%s); mkdir -p "$ST/$N/Mac" "$ST/$N/Windows"
  ditto "$R/build/mac/Zircon RC.app" "$ST/$N/Mac/Zircon RC.app"
  mkdir -p "$ST/$N/Mac/helper/zremote"; cp remote/mac/zremote/*.py "$ST/$N/Mac/helper/zremote/"
  cp $R/build/mac/.helper-zircon-rc "$ST/$N/Mac/helper/zircon-rc" 2>/dev/null || {
    printf '#!/bin/sh\ncd "$(dirname "$0")" && exec /usr/bin/python3 -m zremote "$@"\n' > "$ST/$N/Mac/helper/zircon-rc"; }
  chmod 755 "$ST/$N/Mac/helper/zircon-rc"
  cp remote/RELEASE-README.md "$ST/$N/Mac/README.md"
  cp remote/PROTOCOL.md "$ST/$N/Mac/PROTOCOL.md"
  cp "$R/build/win/x86_64/Zircon RC.exe" remote/win/README.md "$ST/$N/Windows/"
  mkdir -p "$ST/$N/Windows/32-bit"; cp "$R/build/win/i686/Zircon RC.exe" "$ST/$N/Windows/32-bit/"
  cp remote/START-HERE.md "$ST/$N/START-HERE.md"
  rm -f "$B/Zircon-RC-$RCV.zip"
  (cd $ST && ditto -c -k --norsrc --noextattr --noqtn --keepParent "$N" "$B/Zircon-RC-$RCV.zip")
  mv $ST $B/.prev-${ST:t}
  echo "$B/Zircon-RC-$RCV.zip"
}

build_rapidshots() {
  local B=$R/build/rapidshots; mkdir -p $B
  local FV=1.0
  local EPOCH=$(git -C $R log -1 --format=%ct -- rapidshots 2>/dev/null); EPOCH=${EPOCH:-0}
  local A
  for A in arm64 arm64e; do
    xcrun -sdk iphoneos clang -target $A-apple-ios15.0 -dynamiclib -fobjc-arc -Os -framework Foundation \
      -install_name @loader_path/.jbroot/Library/MobileSubstrate/DynamicLibraries/RapidShots.dylib -o $B/RapidShots.$A rapidshots/fs.m
  done
  rm -f $B/RapidShots.dylib; lipo -create $B/RapidShots.arm64 $B/RapidShots.arm64e -output $B/RapidShots.dylib
  ldid -S $B/RapidShots.dylib
  local s
  for s in $SCHEMES; do
    scheme_paths $s
    local ST=$B/stage-$s-$(date +%s)
    local D=$ST/$PREFIX/Library/MobileSubstrate/DynamicLibraries
    mkdir -p $ST/DEBIAN $D $ST/$PREFIX/Library/PreferenceLoader/Preferences
    install -m 755 $B/RapidShots.dylib $D/RapidShots.dylib
    install -m 644 rapidshots/RapidShots.plist $D/RapidShots.plist
    ln -s /usr/lib/DynamicPatches/AutoPatches.dylib $D/RapidShots.dylib.roothidepatch
    install -m 644 rapidshots/RapidShotsPrefs.plist $ST/$PREFIX/Library/PreferenceLoader/Preferences/RapidShots.plist
    install -m 644 rapidshots/RapidShots.png rapidshots/RapidShots@2x.png rapidshots/RapidShots@3x.png $ST/$PREFIX/Library/PreferenceLoader/Preferences/
    for f in postinst postrm; do install -m 755 rapidshots/debian/$f $ST/DEBIAN/$f; done
    dylib $s $D/RapidShots.dylib; port $s $ST
    cat > $ST/DEBIAN/control <<C
Package: com.ra5i.rapidshots
Name: Rapid Shots
Version: $FV
Architecture: $ARCH
Description: Every press of the screenshot buttons takes a screenshot. Removes the delay iOS adds between screenshots, with a delay setting in Settings.$(untested $s)
Maintainer: ra5i
Author: ra5i
Section: Other Tweaks
Icon: https://ra5i.github.io/Zircon/icons/rapidshots.png
Depends: firmware (>= 15.0), mobilesubstrate, preferenceloader
Homepage: https://github.com/ra5i/Zircon
C
    find $ST -exec touch -h -t $(date -r $EPOCH +%Y%m%d%H%M.%S) {} +
    SOURCE_DATE_EPOCH=$EPOCH dpkg-deb -Zxz --root-owner-group -b $ST $OUT/com.ra5i.rapidshots_${FV}_$ARCH.deb >/dev/null
    mv $ST $B/.prev-${ST:t}
    echo $OUT/com.ra5i.rapidshots_${FV}_$ARCH.deb
  done
}

build_zai() {
  local B=$R/build/zai; mkdir -p $B
  local FV=0.0.3
  local EPOCH=$(git -C $R log -1 --format=%ct -- zai 2>/dev/null); EPOCH=${EPOCH:-0}
  local A
  for A in arm64 arm64e; do
    xcrun -sdk iphoneos clang -target $A-apple-ios15.0 -dynamiclib -fobjc-arc -Os -framework Foundation -framework UIKit -framework QuartzCore -Wno-deprecated-declarations \
      -install_name @loader_path/.jbroot/Library/MobileSubstrate/DynamicLibraries/ZirconAI.dylib -o $B/ZirconAI.$A zai/zai.m
  done
  rm -f $B/ZirconAI.dylib; lipo -create $B/ZirconAI.arm64 $B/ZirconAI.arm64e -output $B/ZirconAI.dylib
  ldid -S $B/ZirconAI.dylib
  local s
  for s in $SCHEMES; do
    scheme_paths $s
    local ST=$B/stage-$s-$(date +%s)
    local D=$ST/$PREFIX/Library/MobileSubstrate/DynamicLibraries
    mkdir -p $ST/DEBIAN $D $ST/$PREFIX/Library/PreferenceLoader/Preferences
    install -m 755 $B/ZirconAI.dylib $D/ZirconAI.dylib
    install -m 644 zai/ZirconAI.plist $D/ZirconAI.plist
    ln -s /usr/lib/DynamicPatches/AutoPatches.dylib $D/ZirconAI.dylib.roothidepatch
    install -m 644 zai/ZirconAIPrefs.plist $ST/$PREFIX/Library/PreferenceLoader/Preferences/ZirconAI.plist
    install -m 644 zai/ZirconAI.png zai/ZirconAI@2x.png zai/ZirconAI@3x.png $ST/$PREFIX/Library/PreferenceLoader/Preferences/
    for f in postinst postrm; do install -m 755 zai/debian/$f $ST/DEBIAN/$f; done
    dylib $s $D/ZirconAI.dylib; port $s $ST
    cat > $ST/DEBIAN/control <<C
Package: com.ra5i.zircon-ai
Name: Zircon MCP
Version: $FV
Architecture: $ARCH
Description: MCP server support for a paired Mac: screen layout, system state, crash reports, class lists and method tracing, including inside apps you list. Off until you turn it on in Settings.$(untested $s)
Maintainer: ra5i
Author: ra5i
Section: Zircon Tweaks
Icon: https://ra5i.github.io/Zircon/icons/zircon-ai.png
Depends: firmware (>= 16.0), mobilesubstrate, preferenceloader, com.ra5i.zircon-rc (>= 0.1.1)
Homepage: https://github.com/ra5i/Zircon
C
    find $ST -exec touch -h -t $(date -r $EPOCH +%Y%m%d%H%M.%S) {} +
    SOURCE_DATE_EPOCH=$EPOCH dpkg-deb -Zxz --root-owner-group -b $ST $OUT/com.ra5i.zircon-ai_${FV}_$ARCH.deb >/dev/null
    mv $ST $B/.prev-${ST:t}
    echo $OUT/com.ra5i.zircon-ai_${FV}_$ARCH.deb
  done
}

build_safari() {
  # Package: com.ra5i.safari-ios18, Name: Safari iOS 18 Compatibility Pack, Section: Other Tweaks.
  # Its payload is the ported WebKit (Safari-18-iOS-18.0, 5a55dc21) plus the Safari loader. Neither
  # exists yet: the engine does not build (docs/othertweaks/webkit-ledger.md, gate 1). An empty
  # package would claim a port that is not there, so this refuses.
  echo "Safari iOS 18 Compatibility Pack: not built. No working engine yet (webkit-ledger.md, gate 1 blocked)." >&2
  return 3
}

rc=0
[[ $WHAT == rc || $WHAT == all ]] && build_rc
[[ $WHAT == win || $WHAT == all ]] && build_win
[[ $WHAT == mac || $WHAT == all ]] && build_mac
[[ $WHAT == zip || $WHAT == all ]] && build_zip
[[ $WHAT == rapidshots || $WHAT == all ]] && build_rapidshots
[[ $WHAT == zai || $WHAT == all ]] && build_zai
if [[ $WHAT == safari || $WHAT == all ]]; then build_safari || rc=$?; fi
exit $rc
