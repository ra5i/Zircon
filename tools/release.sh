#!/bin/zsh
# Build every release artifact into dist/release: rootless, rootful and roothide .debs (Zircon,
# Zircon Libraries; Zircon RC goes into the APT repo only), the Mac zip,
# SHA256SUMS and the Pages site with the APT repo. The folder is rebuilt each run, so it only ever
# holds the current version. Publish it with tools/publish.sh.
# Usage: zsh tools/release.sh            (run tools/render-art.sh first if the banner changed)
set -euo pipefail
R=${0:A:h:h}; cd $R
V=$(sed -n 's/^VERSION = "\(.*\)"/\1/p' patcher/zircon)
PY=${PYTHON:-$R/.venv/bin/python}
$PY -m unittest discover -s tests/unit 2>/dev/null || $PY -m unittest discover -s tests/unit
$PY tools/build_site.py docs --check
D=$R/dist/release; rm -rf $D; mkdir -p $D
DEBS=()
for scheme in rootless rootful roothide; do
  DEBS+=($(zsh tools/build-libraries-deb.sh $D $scheme) $(zsh tools/build-deb.sh $D $scheme))
done
rm -rf $D/stage-deb-*(N) $D/stage-lib-*(N)

Z=$D/zircon-$V; mkdir -p $Z/profiles $Z/frameworks
cp patcher/zircon $Z/zircon; chmod 755 $Z/zircon
for d in profiles/*/; do
  ls $d*.patch.json >/dev/null 2>&1 || continue
  mkdir -p $Z/profiles/${d:t}; cp $d*.patch.json $Z/profiles/${d:t}/
done
for fw in library/adapters/*/build/device/*.framework; do ditto $fw $Z/frameworks/${fw:t}; done
cp library/VERSION $Z/LIBRARIES_VERSION
mkdir -p $Z/engine $Z/db; cp library/engine/zircon_engine.py $Z/engine/; cp library/db/*.zdb library/db/replace.txt $Z/db/
(cd $D && ditto -c -k --norsrc --noextattr --noqtn --keepParent zircon-$V zircon-$V.zip && rm -rf zircon-$V)
(cd $D && shasum -a 256 zircon-$V.zip ${DEBS:t} > SHA256SUMS)

# Other Tweaks packages share the APT repo but not the Zircon GitHub release (they are versioned on
# their own). publish.sh replaces gh-pages, so leaving them out here would drop them from the repo.
OTHER=($(zsh othertweaks/build-packages.sh rc all))

$PY tools/build_site.py pages $D/pages
zsh tools/build-apt-repo.sh $D/pages $DEBS $OTHER >/dev/null
print -l $DEBS $OTHER $D/zircon-$V.zip $D/SHA256SUMS $D/pages
