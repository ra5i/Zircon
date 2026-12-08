#!/bin/zsh
# Build the Other Tweaks packages. Each package is built only when it has a working payload.
#   zsh othertweaks/build-packages.sh [rc|mac|safari|all] [rootless|rootful|roothide|all]
# Output: othertweaks/build/debs/ and othertweaks/build/mac/  (git-ignored)
set -euo pipefail
R=${0:A:h}; cd $R
WHAT=${1:-all}; SCHEMES=${2:-all}
[[ $SCHEMES == all ]] && SCHEMES=(rootless rootful roothide) || SCHEMES=($SCHEMES)
OUT=$R/build/debs; mkdir -p $OUT
V=0.0.1

# Homebrew ldid 2.1.5 links libplist-2.0.4, which a libplist upgrade removes. Use the older
# keg if it is still installed rather than changing Homebrew.
if ! ldid -e /usr/bin/true >/dev/null 2>&1; then
  for d in /opt/homebrew/Cellar/libplist/*/lib(N); do
    [[ -e $d/libplist-2.0.4.dylib ]] && export DYLD_LIBRARY_PATH=$d && break
  done
  ldid -e /usr/bin/true >/dev/null 2>&1 || { echo "ldid does not run (libplist); reinstall ldid" >&2; exit 1; }
fi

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
  local EPOCH=$(git -C $R log -1 --format=%ct -- remote/phone/probe.c 2>/dev/null); EPOCH=${EPOCH:-0}
  xcrun -sdk iphoneos clang -target arm64-apple-ios15.0 -Wall -Wextra -Werror -O2 \
    -o $B/zircon-rc-probe remote/phone/probe.c
  ldid -S $B/zircon-rc-probe
  for s in $SCHEMES; do
    scheme_paths $s
    local ST=$B/stage-$s-$(date +%s); mkdir -p $ST/DEBIAN $ST/$PREFIX/usr/bin
    cp $B/zircon-rc-probe $ST/$PREFIX/usr/bin/; chmod 755 $ST/$PREFIX/usr/bin/zircon-rc-probe
    cat > $ST/DEBIAN/control <<C
Package: com.ra5i.zircon-rc
Name: Zircon RC
Version: $V
Architecture: $ARCH
Description: Probe stage: checks the USB link to the Zircon RC Mac tool. No screen view or control yet.
Maintainer: ra5i
Author: ra5i
Section: Other Tweaks
Homepage: https://github.com/ra5i/Zircon
C
    # Same source, same bytes: pin every timestamp to the probe's last commit.
    find $ST -exec touch -h -t $(date -r $EPOCH +%Y%m%d%H%M.%S) {} +
    SOURCE_DATE_EPOCH=$EPOCH dpkg-deb -Zxz --root-owner-group -b $ST $OUT/com.ra5i.zircon-rc_${V}_$ARCH.deb >/dev/null
    mv $ST $B/.prev-${ST:t}
    echo $OUT/com.ra5i.zircon-rc_${V}_$ARCH.deb
  done
}

build_mac() {
  # Zircon RC Helper for the Mac: the zremote package plus a `zircon-rc` launcher (/usr/bin/python3).
  local M=$R/build/mac; mkdir -p $M
  local EPOCH=$(git -C $R log -1 --format=%ct -- remote/mac 2>/dev/null); EPOCH=${EPOCH:-0}
  local N=zircon-rc-mac-$V; local ST=$M/stage-$(date +%s); mkdir -p $ST/$N/zremote
  cp remote/mac/zremote/*.py $ST/$N/zremote/
  cat > $ST/$N/zircon-rc <<'S'
#!/bin/sh
# Zircon RC Helper. Usage: ./zircon-rc setup | doctor | devices | ssh [command]
cd "$(dirname "$0")" && exec /usr/bin/python3 -m zremote "$@"
S
  chmod 755 $ST/$N/zircon-rc
  find $ST -exec touch -h -t $(date -r $EPOCH +%Y%m%d%H%M.%S) {} +
  (cd $ST && rm -f $M/$N.zip && zip -qrX $M/$N.zip $N)
  mv $ST $M/.prev-${ST:t}
  echo $M/$N.zip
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
[[ $WHAT == mac || $WHAT == all ]] && build_mac
if [[ $WHAT == safari || $WHAT == all ]]; then build_safari || rc=$?; fi
exit $rc
