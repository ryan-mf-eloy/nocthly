#!/bin/bash
# Checks that the app carries what reads the music that plays, and shows whether it works on this Mac.
# Only what is missing or broken in the app fails. What this macOS allows, and a Mac where nothing plays, do not.
# usage: ci-media.sh <Nocthly.app>
set -uo pipefail
cd "$(dirname "$0")/.."
app=$(cd "${1:?usage: ci-media.sh <Nocthly.app>}" && pwd) || exit 1
script=$app/Contents/Resources/mediaremote-adapter.pl
framework=$app/Contents/Frameworks/MediaRemoteAdapter.framework
binary=$framework/MediaRemoteAdapter
vendor=Vendor/mediaremote-adapter
fail() { echo "FAILED: $1"; exit 1; }

[ -f "$script" ] || fail "the app has no mediaremote-adapter.pl"
[ -f "$binary" ] || fail "the app has no MediaRemoteAdapter.framework"
cmp -s "$script" "$vendor/bin/mediaremote-adapter.pl" || fail "the script in the app is not the one in $vendor"
codesign --verify --strict "$framework" || fail "the signature of MediaRemoteAdapter.framework"
echo "MediaRemoteAdapter: $(lipo -archs "$binary")"
symbols=$(nm -gU "$binary")
for name in stream get send seek shuffle repeat; do
  # The script looks for them by name.
  grep -q "_adapter_${name}_env$" <<< "$symbols" || fail "MediaRemoteAdapter does not export adapter_${name}_env"
done

# The other way: the words of the players that ScriptablePlayer.swift counts on, as this Mac has them. A test compiles the scripts.
for player in Music TV "QuickTime Player"; do
  words=$(sdef "/System/Applications/$player.app" 2>/dev/null | grep -oE '<property name="(player state|player position|current track|persistent ID|raw data|show|shuffle enabled|song repeat|current time|playing|duration)"' | cut -d'"' -f2 | sort -u | paste -sd, -)
  echo "Dictionary of $player: ${words:-not read}"
done

mkdir -p build artifacts/logs
adapter() { # adapter <seconds> <arguments ...>
  perl -e 'alarm shift; exec @ARGV' "$1" /usr/bin/perl "$script" "$framework" "${@:2}"
}
echo "What plays now:"
adapter 15 get < /dev/null 2>&1 | cut -c 1-400
echo "get ended with ${PIPESTATUS[0]}"

# Something that says it plays, since nothing does here. It has to be an app: the adapter passes over what a plain program
# changes.
player_app=$PWD/build/MediaTestPlayer.app
client=$player_app/Contents/MacOS/MediaTestPlayer
rm -rf "$player_app" && mkdir -p "$player_app/Contents/MacOS"
cat > "$player_app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>app.nocthly.MediaTestPlayer</string>
<key>CFBundleExecutable</key><string>MediaTestPlayer</string>
<key>CFBundleName</key><string>MediaTestPlayer</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
if ! clang -fobjc-arc -framework Foundation -framework MediaPlayer "$vendor"/src/test/*.m -o "$client"; then
  echo "The test client did not compile. The rest was not tried."
  exit 0
fi
codesign --force --sign - "$player_app" 2>/dev/null
adapter 30 "$client" test < /dev/null 2>&1 | cut -c 1-400
echo "test ended with ${PIPESTATUS[0]}: 0 means that this macOS lets the adapter read what plays"

# The stream as the app reads it, while it is paused, moved and played again.
stream=artifacts/logs/media-stream.jsonl
open -n -g "$player_app" || echo "The test player did not open."
sleep 2
ADAPTER_TEST_MODE=1 adapter 9 stream --micros < /dev/null > "$stream" 2> artifacts/logs/media-stream-errors.log & reader=$!
sleep 3
for command in "send 1" "seek 60000000" "send 0"; do
  # shellcheck disable=SC2086
  adapter 10 $command < /dev/null 2>&1 | cut -c 1-400
  echo "$command ended with ${PIPESTATUS[0]}"
  sleep 1
done
wait "$reader"
pkill -f "^$client"
echo "The stream wrote $(wc -l < "$stream" | tr -d ' ') lines:"
cut -c 1-600 "$stream"
cut -c 1-400 artifacts/logs/media-stream-errors.log | head -20
# A player may say it with its speed alone.
if grep -qE '"playing":false|"diff":true.*"playbackRate":0[,}]' "$stream" && grep -q '"bundleIdentifier"' "$stream"; then
  echo "The stream followed the pause."
else
  echo "::warning title=Player::The stream did not say that the test player paused. On this Mac nothing proves that the player follows what plays."
fi
exit 0
