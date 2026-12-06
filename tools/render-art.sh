#!/bin/zsh
# Render the README banner from tools/banner.html with headless Chrome.
# Usage: zsh tools/render-art.sh
set -euo pipefail
R=${0:A:h:h}
CHROME=${CHROME:-"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"}
profile=$(mktemp -d)
"$CHROME" --headless --disable-gpu --hide-scrollbars --default-background-color=00000000 \
  --user-data-dir=$profile --force-device-scale-factor=2 --window-size=1280,400 \
  --screenshot=$R/assets/brand/banner.png "file://$R/tools/banner.html" >/dev/null 2>&1
rm -rf $profile
echo $R/assets/brand/banner.png
