#!/bin/bash
# Launches the app on the runner and captures what is really on screen.
set -uo pipefail
cd "$(dirname "$0")/.."
bin=build/DerivedData/Build/Products/Release/Nocthly.app/Contents/MacOS/Nocthly
[ -x "$bin" ] || { echo "app not built"; exit 1; }
mkdir -p artifacts/screens
# Runner images disable motion and transparency; users have them on.
defaults write com.apple.universalaccess reduceMotion -bool false 2>/dev/null || true
defaults write com.apple.universalaccess reduceTransparency -bool false 2>/dev/null || true

"$bin" --visible-to-capture 2> artifacts/logs/visible.log & pid=$!
sleep 3
screencapture -x artifacts/screens/visible-1.png; sleep 0.6
screencapture -x artifacts/screens/visible-2.png
screencapture -v -V 4 artifacts/screens/motion.mov 2>&1 | tail -2
ps -o %cpu,rss -p "$pid"
kill "$pid"; wait "$pid" 2>/dev/null

"$bin" 2> artifacts/logs/hidden.log & pid=$!
sleep 3
screencapture -x artifacts/screens/hidden-1.png; sleep 0.6
screencapture -x artifacts/screens/hidden-2.png
kill "$pid"; wait "$pid" 2>/dev/null
cat artifacts/logs/visible.log artifacts/logs/hidden.log
sips -g pixelWidth -g pixelHeight artifacts/screens/*.png
