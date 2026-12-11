#!/bin/zsh
# Build the Zircon tweak .deb: Zircon.app and the zircon command. Frameworks and profiles ship in the
# separate Zircon Libraries package (tools/build-libraries-deb.sh), which this package depends on.
# Usage: zsh tools/build-deb.sh [out-dir] [rootless|rootful|roothide]      (defaults: dist/, rootless)
set -euo pipefail
R=${0:A:h:h}; cd $R
LIBV=$(<library/VERSION)
V=$(sed -n 's/^VERSION = "\(.*\)"/\1/p' patcher/zircon)
PKG=com.ra5i.zircon
OUT=${1:-dist}; SCHEME=${2:-rootless}; ST=$OUT/stage-deb-$SCHEME; rm -rf $ST; mkdir -p $ST/DEBIAN
case $SCHEME in
  rootless) P=$ST/var/jb; ARCH=iphoneos-arm64;  PY=/var/jb/usr/bin/python3 ;;
  rootful)  P=$ST;        ARCH=iphoneos-arm;    PY=/usr/bin/python3 ;;
  roothide) P=$ST;        ARCH=iphoneos-arm64e; PY=/usr/bin/python3 ;;
  *) echo "scheme must be rootless, rootful or roothide" >&2; exit 2 ;;
esac
mkdir -p $P/usr/bin
# iOS has no /usr/bin/env: point the shebang at the jailbreak's python3.
sed "1s|.*|#!$PY|" patcher/zircon > $P/usr/bin/zircon; chmod 755 $P/usr/bin/zircon
mkdir -p $P/Applications
zsh app/build.sh device ${ST:A}/app >/dev/null; ditto $ST/app/Zircon.app $P/Applications/Zircon.app; rm -rf $ST/app
for s in postinst prerm postrm; do cp tools/deb/$s $ST/DEBIAN/$s; chmod 755 $ST/DEBIAN/$s; done
cat > $ST/DEBIAN/control <<C
Package: $PKG
Name: Zircon
Version: $V
Architecture: $ARCH
Description: Patch unsupported apps for your older iOS device.
Maintainer: ra5i
Author: ra5i
Section: Zircon Tweaks
Depends: python3, ldid, uikittools, com.ra5i.zircon-libraries (>= $LIBV)
Homepage: https://github.com/ra5i/Zircon
Depiction: https://ra5i.github.io/Zircon/depiction/$PKG.html
SileoDepiction: https://ra5i.github.io/Zircon/depiction/$PKG.json
Icon: https://ra5i.github.io/Zircon/CydiaIcon.png
C
DEB=$OUT/${PKG}_${V}_$ARCH.deb
dpkg-deb -Zxz --root-owner-group -b $ST $DEB >/dev/null
rm -rf $ST

echo $DEB
