#!/bin/bash
# Does what a person does with the disk image: opens it, copies the app out and starts it, with sample data.
# usage: check-release.sh <Nocthly.dmg>
set -euo pipefail
cd "$(dirname "$0")/.."
dmg=${1:?usage: check-release.sh <Nocthly.dmg>}
fail() { echo "FAILED: $1"; exit 1; }
mkdir -p artifacts/logs
work=$(mktemp -d); volume=$work/volume; pid=
cleanup() {
  [ -z "$pid" ] || kill "$pid" 2>/dev/null || true
  hdiutil detach "$volume" -force > /dev/null 2>&1 || true
  rm -rf "$work"
}
trap cleanup EXIT

hdiutil verify "$dmg"
hdiutil attach "$dmg" -nobrowse -readonly -mountpoint "$volume" > /dev/null
[ "$(readlink "$volume/Applications")" = /Applications ] || fail "no way to Applications in the disk image"
app=$work/Nocthly.app
ditto "$volume/Nocthly.app" "$app"
hdiutil detach "$volume" > /dev/null

codesign --verify --strict --deep "$app"
echo "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist"), $(lipo -archs "$app/Contents/MacOS/Nocthly")"
# macOS asks for permissions with these words, in the language of the Mac.
asks=$(plutil -convert json -o - "$app/Contents/Info.plist" | grep -oE 'NS[A-Za-z]+UsageDescription' | sort -u)
[ -n "$asks" ] || fail "the app does not say why it asks for permissions"
for language in en pt-BR; do
  for key in $asks; do
    plutil -extract "$key" raw "$app/Contents/Resources/$language.lproj/InfoPlist.strings" > /dev/null || fail "no $key in $language"
  done
done
scripts/ci-media.sh "$app"

# It opens the panel, measures itself and quits.
NOCTHLY_PERF=1 "$app/Contents/MacOS/Nocthly" --demo --fake-notch > artifacts/logs/release-perf.json 2> artifacts/logs/release-app.log & pid=$!
for _ in $(seq 1 180); do kill -0 "$pid" 2>/dev/null || break; sleep 1; done
if kill -0 "$pid" 2>/dev/null; then fail "the app did not quit"; fi
code=0; wait "$pid" || code=$?; pid=
[ "$code" -eq 0 ] || { cat artifacts/logs/release-app.log; fail "the app ended with $code"; }
grep -q openingMilliseconds artifacts/logs/release-perf.json || fail "the panel did not open"
cat artifacts/logs/release-perf.json
echo "The disk image opens and so does the app."
