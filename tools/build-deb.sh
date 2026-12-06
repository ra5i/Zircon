#!/bin/zsh
# Build a Zircon .deb: Zircon.app, the zircon command, profiles and prebuilt frameworks.
# Usage: zsh tools/build-deb.sh [out-dir] [rootless|rootful|roothide]      (defaults: dist/, rootless)
set -euo pipefail
R=${0:A:h:h}; cd $R
V=$(sed -n 's/^VERSION = "\(.*\)"/\1/p' patcher/zircon)
PKG=com.ra5i.zircon; OLD=io.github.ra5i.zircon
OUT=${1:-dist}; SCHEME=${2:-rootless}; ST=$OUT/stage-deb-$SCHEME; rm -rf $ST; mkdir -p $ST/DEBIAN
case $SCHEME in
  rootless) P=$ST/var/jb; ARCH=iphoneos-arm64;  PY=/var/jb/usr/bin/python3 ;;
  rootful)  P=$ST;        ARCH=iphoneos-arm;    PY=/usr/bin/python3 ;;
  roothide) P=$ST;        ARCH=iphoneos-arm64e; PY=/usr/bin/python3 ;;
  *) echo "scheme must be rootless, rootful or roothide" >&2; exit 2 ;;
esac
mkdir -p $P/usr/bin $P/usr/share/zircon/profiles $P/usr/share/zircon/frameworks
# iOS has no /usr/bin/env: point the shebang at the jailbreak's python3.
sed "1s|.*|#!$PY|" patcher/zircon > $P/usr/bin/zircon; chmod 755 $P/usr/bin/zircon
for d in profiles/*/; do
  ls $d*.patch.json >/dev/null 2>&1 || continue
  mkdir -p $P/usr/share/zircon/profiles/${d:t}; cp $d*.patch.json $P/usr/share/zircon/profiles/${d:t}/
done
for fw in library/adapters/*/build/device/*.framework; do ditto $fw $P/usr/share/zircon/frameworks/${fw:t}; done
mkdir -p $P/Applications
zsh app/build.sh device ${ST:A}/app >/dev/null; ditto $ST/app/Zircon.app $P/Applications/Zircon.app; rm -rf $ST/app
for s in postinst prerm; do cp tools/deb/$s $ST/DEBIAN/$s; chmod 755 $ST/DEBIAN/$s; done
cat > $ST/DEBIAN/control <<C
Package: $PKG
Name: Zircon
Version: $V
Architecture: $ARCH
Description: Patch decrypted IPAs of newer apps for iOS 16, then install them with TrollStore.
Maintainer: ra5i
Author: ra5i
Section: Utilities
Depends: python3, ldid, uikittools
Conflicts: $OLD (<< 0.5.0)
Replaces: $OLD (<< 0.5.0)
Homepage: https://github.com/ra5i/Zircon
Depiction: https://ra5i.github.io/Zircon/depiction/$PKG.html
SileoDepiction: https://ra5i.github.io/Zircon/depiction/$PKG.json
Icon: https://ra5i.github.io/Zircon/CydiaIcon.png
C
DEB=$OUT/${PKG}_${V}_$ARCH.deb
dpkg-deb -Zxz --root-owner-group -b $ST $DEB >/dev/null
rm -rf $ST

# Until 0.4.0 the package was named $OLD. This empty package of that name moves
# existing installs to $PKG on their next upgrade; it can be removed afterwards.
mkdir -p $ST/DEBIAN
cat > $ST/DEBIAN/control <<C
Package: $OLD
Name: Zircon (old name)
Version: $V
Architecture: $ARCH
Description: Transitional package: Zircon is now $PKG. You can remove this one.
Maintainer: ra5i
Author: ra5i
Section: Utilities
Depends: $PKG (>= $V)
C
dpkg-deb -Zxz --root-owner-group -b $ST $OUT/${OLD}_${V}_$ARCH.deb >/dev/null
rm -rf $ST
echo $DEB
