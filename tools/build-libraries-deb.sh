#!/bin/zsh
# Build the Zircon Libraries .deb: the compatibility frameworks and patch profiles the zircon command uses.
# It has its own version (library/VERSION) and is updated far more often than the Zircon tweak, which
# depends on it. Usage: zsh tools/build-libraries-deb.sh [out-dir] [rootless|rootful|roothide]
set -euo pipefail
R=${0:A:h:h}; cd $R
V=$(<library/VERSION)
PKG=com.ra5i.zircon-libraries
OUT=${1:-dist}; SCHEME=${2:-rootless}; ST=$OUT/stage-lib-$SCHEME; rm -rf $ST; mkdir -p $ST/DEBIAN
case $SCHEME in
  rootless) P=$ST/var/jb; ARCH=iphoneos-arm64 ;;
  rootful)  P=$ST;        ARCH=iphoneos-arm ;;
  roothide) P=$ST;        ARCH=iphoneos-arm64e ;;
  *) echo "scheme must be rootless, rootful or roothide" >&2; exit 2 ;;
esac
Z=$P/usr/share/zircon; mkdir -p $Z/profiles $Z/frameworks
for d in profiles/*/; do
  ls $d*.patch.json >/dev/null 2>&1 || continue
  mkdir -p $Z/profiles/${d:t}; cp $d*.patch.json $Z/profiles/${d:t}/
done
for fw in library/adapters/*/build/device/*.framework; do ditto $fw $Z/frameworks/${fw:t}; done
# The universal engine and the iOS symbol databases it reads.
mkdir -p $Z/engine $Z/db; cp library/engine/zircon_engine.py $Z/engine/; cp library/db/*.zdb library/db/replace.txt $Z/db/
echo $V > $Z/LIBRARIES_VERSION
# Files moved here from the combined com.ra5i.zircon 0.0.1 package.
cat > $ST/DEBIAN/control <<C
Package: $PKG
Name: Zircon Libraries
Version: $V
Architecture: $ARCH
Description: Frameworks, patch profiles, the universal patching engine and the iOS symbol database Zircon uses to run newer apps on iOS 16 (iOS 16.2 to 18 APIs).
Maintainer: ra5i
Author: ra5i
Section: Zircon Tweaks
Replaces: com.ra5i.zircon (<= 0.0.1)
Homepage: https://github.com/ra5i/Zircon
Depiction: https://ra5i.github.io/Zircon/depiction/$PKG.html
SileoDepiction: https://ra5i.github.io/Zircon/depiction/$PKG.json
Icon: https://ra5i.github.io/Zircon/CydiaIcon.png
C
DEB=$OUT/${PKG}_${V}_$ARCH.deb
dpkg-deb -Zxz --root-owner-group -b $ST $DEB >/dev/null
rm -rf $ST
echo $DEB
