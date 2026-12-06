#!/bin/zsh
# Build every release artifact into dist/: rootless, rootful and roothide .debs, the Mac zip,
# SHA256SUMS and the Pages site with the APT repo.
# Usage: zsh tools/release.sh            (run tools/render-art.sh first if the banner changed)
set -euo pipefail
R=${0:A:h:h}; cd $R
V=$(sed -n 's/^VERSION = "\(.*\)"/\1/p' patcher/zircon)
PY=${PYTHON:-$R/.venv/bin/python}
$PY -m unittest discover -s tests/unit 2>/dev/null || $PY -m unittest discover -s tests/unit
$PY tools/build_site.py docs --check
mkdir -p dist; rm -rf dist/pages dist/zircon-$V dist/zircon-$V.zip dist/*.ra5i.zircon_${V}_*.deb(N)
DEBS=()
for scheme in rootless rootful roothide; do DEBS+=($(zsh tools/build-deb.sh dist $scheme)); done
OLDNAME=(dist/io.github.ra5i.zircon_${V}_*.deb)   # transitional packages, for the APT repo only

Z=dist/zircon-$V; mkdir -p $Z/profiles $Z/frameworks
cp patcher/zircon $Z/zircon; chmod 755 $Z/zircon
for d in profiles/*/; do
  ls $d*.patch.json >/dev/null 2>&1 || continue
  mkdir -p $Z/profiles/${d:t}; cp $d*.patch.json $Z/profiles/${d:t}/
done
for fw in library/adapters/*/build/device/*.framework; do ditto $fw $Z/frameworks/${fw:t}; done
(cd dist && ditto -c -k --norsrc --noextattr --noqtn --keepParent zircon-$V zircon-$V.zip)
(cd dist && shasum -a 256 zircon-$V.zip ${DEBS:t} > SHA256SUMS)

$PY tools/build_site.py pages dist/pages
zsh tools/build-apt-repo.sh dist/pages $DEBS $OLDNAME >/dev/null
print -l $DEBS dist/zircon-$V.zip dist/SHA256SUMS dist/pages
