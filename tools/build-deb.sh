#!/bin/zsh
# Build the rootless ZIRCON .deb (patcher + profiles + prebuilt frameworks).
# Usage: zsh tools/build-deb.sh [out-dir]      (default: dist/)
set -euo pipefail
R=${0:A:h:h}; cd $R
V=$(sed -n 's/^VERSION = "\(.*\)"/\1/p' patcher/zircon)
OUT=${1:-dist}; ST=$OUT/stage-deb; rm -rf $ST; mkdir -p $ST/DEBIAN
P=$ST/var/jb; mkdir -p $P/usr/bin $P/usr/share/zircon/profiles $P/usr/share/zircon/frameworks
# iOS has no /usr/bin/env: point the shebang at Procursus' python3.
sed '1s|.*|#!/var/jb/usr/bin/python3|' patcher/zircon > $P/usr/bin/zircon; chmod 755 $P/usr/bin/zircon
for d in profiles/*/; do
  ls $d*.patch.json >/dev/null 2>&1 || continue
  mkdir -p $P/usr/share/zircon/profiles/${d:t}; cp $d*.patch.json $P/usr/share/zircon/profiles/${d:t}/
done
for fw in library/adapters/*/build/device/*.framework; do ditto $fw $P/usr/share/zircon/frameworks/${fw:t}; done
cat > $ST/DEBIAN/control <<C
Package: io.github.ra5i.zircon
Name: ZIRCON
Version: $V
Architecture: iphoneos-arm64
Description: Run newer iOS apps on iOS 16. Patch your own decrypted IPA on the phone, then install it with TrollStore.
Maintainer: ra5i
Author: ra5i
Section: Utilities
Depends: python3, ldid
Homepage: https://github.com/ra5i/Zircon
Depiction: https://ra5i.github.io/Zircon/depiction/io.github.ra5i.zircon.html
SileoDepiction: https://ra5i.github.io/Zircon/depiction/io.github.ra5i.zircon.json
Icon: https://ra5i.github.io/Zircon/CydiaIcon.png
C
DEB=$OUT/io.github.ra5i.zircon_${V}_iphoneos-arm64.deb
dpkg-deb -Zxz --root-owner-group -b $ST $DEB >/dev/null
rm -rf $ST
echo $DEB
