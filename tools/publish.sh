#!/bin/zsh
# Publish dist/release (from tools/release.sh): replace the gh-pages site with it and create the
# GitHub release. gh-pages is replaced, not merged, so old .debs never pile up in the APT repo.
# Usage: zsh tools/publish.sh
set -euo pipefail
R=${0:A:h:h}; cd $R
V=$(sed -n 's/^VERSION = "\(.*\)"/\1/p' patcher/zircon)
D=$R/dist/release
[[ -f $D/zircon-$V.zip ]] || { print -u2 "dist/release has no $V build; run tools/release.sh first"; exit 1; }
NOTES=$(${PYTHON:-python3} tools/build_site.py note)

W=$(mktemp -d); trap 'rm -rf $W' EXIT
git clone -q -b gh-pages "$(git remote get-url origin)" $W/site
rsync -a --delete --exclude .git --exclude .github $D/pages/ $W/site/
git -C $W/site add -A
git -C $W/site -c user.name=ra5i -c user.email=362321155+ra5i@users.noreply.github.com commit -qm "Publish $V" && git -C $W/site push -q

gh release create v$V $D/*.deb $D/zircon-$V.zip $D/SHA256SUMS --title "Zircon $V" --notes "$NOTES"
