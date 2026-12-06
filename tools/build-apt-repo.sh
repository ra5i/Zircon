#!/bin/zsh
# Build the Sileo/Zebra APT repo tree for GitHub Pages from .deb files.
# Usage: zsh tools/build-apt-repo.sh <repo-dir> <deb>...
set -euo pipefail
R=${0:A:h:h}; REPO=$1; shift
mkdir -p $REPO/debs $REPO/depiction
for d in "$@"; do cp $d $REPO/debs/; done
cd $REPO
dpkg-scanpackages -m debs /dev/null 2>/dev/null | sed "s/^Sileodepiction:/SileoDepiction:/" > Packages
xz -kf9 Packages; bzip2 -kf9 Packages
python3 -I - <<'P'
import hashlib, os, time
files = ["Packages", "Packages.xz", "Packages.bz2"]
lines = ["Origin: Zircon", "Label: Zircon", "Suite: stable", "Version: 1.0", "Codename: ios",
         "Architectures: iphoneos-arm64 iphoneos-arm iphoneos-arm64e", "Components: main",
         "Description: Zircon.app and patch profiles for running newer app builds on iOS 16",
         "Date: " + time.strftime("%a, %d %b %Y %H:%M:%S UTC", time.gmtime())]
for algo, name in (("md5", "MD5Sum"), ("sha256", "SHA256")):
    lines.append(name + ":")
    for f in files:
        d = open(f, "rb").read()
        lines.append(f" {hashlib.new(algo, d).hexdigest()} {len(d)} {f}")
open("Release", "w").write("\n".join(lines) + "\n")
P
touch .nojekyll
echo "repo ready in $REPO"
