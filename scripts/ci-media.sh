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

mkdir -p build artifacts/logs
adapter() { # adapter <seconds> <arguments ...>
  perl -e 'alarm shift; exec @ARGV' "$1" /usr/bin/perl "$script" "$framework" "${@:2}"
}
echo "What plays now:"
adapter 15 get < /dev/null 2>&1 | cut -c 1-400
echo "get ended with ${PIPESTATUS[0]}"

# A program that says it plays something, since nothing does here.
client=$PWD/build/MediaRemoteAdapterTestClient
if ! clang -fobjc-arc -framework Foundation -framework MediaPlayer "$vendor"/src/test/*.m -o "$client"; then
  echo "The test client did not compile. The rest was not tried."
  exit 0
fi
adapter 30 "$client" test < /dev/null 2>&1 | cut -c 1-400
echo "test ended with ${PIPESTATUS[0]}: 0 means that this macOS lets the adapter read what plays"

# The stream as the app reads it, while it is paused, moved and played again.
stream=artifacts/logs/media-stream.jsonl
sleep 12 | "$client" > /dev/null 2>&1 & player=$!
sleep 1
ADAPTER_TEST_MODE=1 adapter 9 stream --micros < /dev/null > "$stream" 2> artifacts/logs/media-stream-errors.log & reader=$!
sleep 3
for command in "send 1" "seek 60000000" "send 0"; do
  # shellcheck disable=SC2086
  adapter 10 $command < /dev/null 2>&1 | cut -c 1-400
  echo "$command ended with ${PIPESTATUS[0]}"
  sleep 1
done
wait "$reader"
kill "$player" 2>/dev/null; wait "$player" 2>/dev/null
echo "The stream wrote $(wc -l < "$stream" | tr -d ' ') lines:"
cut -c 1-600 "$stream"
cut -c 1-400 artifacts/logs/media-stream-errors.log | head -20
exit 0
