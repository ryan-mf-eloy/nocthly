#!/bin/bash
# Builds Nocthly.app for Apple silicon and packages it in dist/. Signs and notarizes when the secrets are present; without
# them the app is signed ad hoc, and everything else is the same.
# usage: release.sh [version], or the one of project.yml
set -euo pipefail
cd "$(dirname "$0")/.."
version=${1:-$(sed -nE 's/.*MARKETING_VERSION: "([^"]+)".*/\1/p' project.yml)}
[[ $version =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]] || { echo "'$version' is not a version macOS accepts: use 1.2 or 1.2.3"; exit 1; }
app=build/Release/Build/Products/Release/Nocthly.app
dmg=dist/Nocthly-$version.dmg
rm -rf dist && mkdir -p dist artifacts/logs
work=$(mktemp -d)
keychain=$work/signing.keychain-db
cleanup() { security delete-keychain "$keychain" 2>/dev/null || true; rm -rf "$work"; }
trap cleanup EXIT

# Before the build, which takes long: a certificate that does not work is known now.
identity=-
options=(--timestamp=none)
is_developer_id=false
if [ -n "${SIGNING_CERT_P12:-}" ]; then
  password=$(uuidgen)
  security create-keychain -p "$password" "$keychain"
  security set-keychain-settings -lut 7200 "$keychain"
  security unlock-keychain -p "$password" "$keychain"
  (umask 077; base64 -d <<< "$SIGNING_CERT_P12" > "$work/cert.p12")
  security import "$work/cert.p12" -k "$keychain" -P "${SIGNING_CERT_PASSWORD:-}" -T /usr/bin/codesign
  rm "$work/cert.p12"
  security set-key-partition-list -S apple-tool:,apple: -s -k "$password" "$keychain" > /dev/null
  # shellcheck disable=SC2046
  security list-keychains -d user -s "$keychain" $(security list-keychains -d user | tr -d '"')
  # A self-signed certificate is not a valid identity for macOS, but it signs.
  found=$(security find-identity -p codesigning "$keychain" | grep -E '[0-9A-F]{40}' | head -1 || true)
  identity=$(awk '{print $2}' <<< "$found")
  [ -n "$identity" ] || { echo "SIGNING_CERT_P12 has no certificate with its key to sign code"; exit 1; }
  if grep -q '"Developer ID Application' <<< "$found"; then is_developer_id=true; options=(--timestamp); fi
fi
if [ -n "${NOTARY_KEY_P8:-}" ] && ! $is_developer_id; then
  echo "Apple only notarizes what is signed with a Developer ID Application certificate"; exit 1
fi

# What this copy is called at Google, Microsoft and GitHub, as docs/AGENDAS.md and docs/GITHUB.md say. What is missing here comes from the project.
for name in GOOGLE_CLIENT_ID GOOGLE_CLIENT_SECRET MICROSOFT_CLIENT_ID GH_CLIENT_ID GH_CLIENT_SECRET; do
  [ -z "${!name:-}" ] || echo "$name = ${!name}"
done > "$work/registration.xcconfig"

# Without the secrets: the build runs code of the packages, and none of it needs them.
env -u SIGNING_CERT_P12 -u SIGNING_CERT_PASSWORD -u NOTARY_KEY_P8 -u NOTARY_KEY_ID -u NOTARY_ISSUER \
  xcodebuild -project Nocthly.xcodeproj -scheme Nocthly -configuration Release \
  -derivedDataPath build/Release -destination 'generic/platform=macOS' -xcconfig "$work/registration.xcconfig" \
  -disableAutomaticPackageResolution -skipMacroValidation -skipPackagePluginValidation \
  ARCHS=arm64 ONLY_ACTIVE_ARCH=NO \
  MARKETING_VERSION="$version" CURRENT_PROJECT_VERSION="${GITHUB_RUN_NUMBER:-1}" build > artifacts/logs/release.log 2>&1 \
  || { grep -E 'error:|BUILD' artifacts/logs/release.log | sort -u | head -100; tail -5 artifacts/logs/release.log; exit 1; }

scripts/sign-app.sh "$app" "$identity" "${options[@]}"

# https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution
mkdir "$work/volume"
ditto "$app" "$work/volume/Nocthly.app"
ln -s /Applications "$work/volume/Applications"
# On a busy machine the volume may still be in use when it ends.
for attempt in 1 2 3; do
  hdiutil create -volname Nocthly -srcfolder "$work/volume" -format UDZO -ov "$dmg" > /dev/null && break
  [ "$attempt" -lt 3 ] || exit 1
  sleep 5
done
if $is_developer_id; then codesign --sign "$identity" --timestamp --identifier app.nocthly.Nocthly.dmg "$dmg"; fi

if [ -n "${NOTARY_KEY_P8:-}" ]; then
  # Only the outermost file is sent. The app inside gets a ticket too, for the zip, which cannot carry one.
  scripts/notarize.sh "$dmg"
  xcrun stapler staple "$dmg"
  xcrun stapler staple "$app"
  spctl --assess --type open --context context:primary-signature --verbose=2 "$dmg"
  spctl --assess --type execute --verbose=2 "$app"
fi

ditto -c -k --keepParent "$app" "dist/Nocthly-$version.zip"
(cd dist && shasum -a 256 -- * > SHA256SUMS.txt)
ls -la dist
