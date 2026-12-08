#!/bin/zsh
# Build a phone tool, sign it, copy it to /usr/local/bin on the USB iPhone and trust it.
#   zsh deploy.sh NAME   (NAME.c and NAME.entitlements in this folder; installs zircon-rc-NAME)
set -e
cd ${0:A:h}
n=$1; out=../build/rc/zircon-rc-$n; mkdir -p ../build/rc
xcrun -sdk iphoneos clang -target arm64-apple-ios15.0 -O2 -Wall -framework CoreFoundation -framework IOSurface $=EXTRA -o $out $n.c
DYLD_LIBRARY_PATH=/opt/homebrew/Cellar/libplist/2.7.0/lib ldid -S$n.entitlements $out
mac=../mac
p=/usr/local/bin/zircon-rc-$n
(cd $mac && /usr/bin/python3 -m zremote ssh --root "cat > \$(jbroot $p).new && chmod 755 \$(jbroot $p).new && mv \$(jbroot $p).new \$(jbroot $p) && jbctl trustcache add \$(jbroot $p) >/dev/null && echo installed $p") < $out
