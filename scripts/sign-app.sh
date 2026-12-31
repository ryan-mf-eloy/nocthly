#!/bin/bash
# Signs Nocthly.app from the inside out, always with the hardened runtime. It can be on without a team too: nothing in the
# app loads code of its own. The only framework is read by /usr/bin/perl, a program of Apple.
# https://developer.apple.com/documentation/xcode/creating-distribution-signed-code-for-the-mac
# usage: sign-app.sh <Nocthly.app> [identity] [more options for codesign ...]
set -euo pipefail
cd "$(dirname "$0")/.."
app=${1:?usage: sign-app.sh <Nocthly.app> [identity] [options ...]}
identity=${2:--}
shift; [ $# -eq 0 ] || shift
[ $# -gt 0 ] || set -- --timestamp=none
fail() { echo "FAILED: $1" >&2; exit 1; }

main=$app/Contents/MacOS/Nocthly
bridge=$app/Contents/MacOS/nocthly-bridge
framework=$app/Contents/Frameworks/MediaRemoteAdapter.framework
expected=$(printf '%s\n' "$framework/Versions/A/MediaRemoteAdapter" "$main" "$bridge" | sort)
found=$(find "$app/Contents" -type f -exec sh -c 'if file -b "$1" | grep -q ^Mach-O; then echo "$1"; fi' _ {} \; | sort)
[ "$found" = "$expected" ] || fail "the app has other code than this script signs: $found"
# What would need the app to accept libraries signed by others.
linked=$(otool -L "$main" | sed 1d | grep -vE '^[[:space:]]+(/System/|/usr/lib/)' || true)
[ -z "$linked" ] || fail "the app links libraries that are not of macOS: $linked"

# A library takes no entitlements and no runtime option: it gets those of the program that loads it.
codesign --force --sign "$identity" "$@" "$framework"
codesign --force --sign "$identity" "$@" --options runtime --identifier app.nocthly.bridge "$bridge"
codesign --force --sign "$identity" "$@" --options runtime --entitlements App/Resources/Nocthly.entitlements "$app"

codesign --verify --strict --deep --verbose=2 "$app"
for item in "$bridge" "$app"; do
  details=$(codesign --display --verbose=2 "$item" 2>&1)
  grep -q 'flags=.*runtime' <<< "$details" || fail "no hardened runtime in $item"
done
entitlements=$(codesign --display --entitlements - --xml "$app" 2>/dev/null)
if grep -qE 'get-task-allow|security\.cs\.' <<< "$entitlements"; then
  fail "the app has an entitlement that opens the hardened runtime"
fi
