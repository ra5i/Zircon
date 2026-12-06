#!/bin/zsh
# Render the README banner and the site's static hero from site/hero.js with headless Chrome.
# Usage: zsh tools/render-art.sh
set -euo pipefail
R=${0:A:h:h}
CHROME=${CHROME:-"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"}
shoot() {  # out width height radius scale
  local profile=$(mktemp -d)
  "$CHROME" --headless --disable-gpu --hide-scrollbars --default-background-color=00000000 \
    --user-data-dir=$profile --force-device-scale-factor=$5 --window-size=$2,$3 --virtual-time-budget=5000 \
    --screenshot=$1 "file://$R/tools/banner.html?w=$2&h=$3&r=$4" >/dev/null 2>&1
  rm -rf $profile
  echo $1
}
cd $R
shoot $R/assets/brand/banner.png 1280 520 20 2
shoot $R/site/hero.png 1200 800 0 1
