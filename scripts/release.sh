#!/bin/bash
# Builds a universal Nocthly.app and packages it. Signs and notarizes when the secrets are present.
set -euo pipefail
cd "$(dirname "$0")/.."
version=${1:?usage: release.sh <version>}
app=build/Release/Build/Products/Release/Nocthly.app
rm -rf dist && mkdir -p dist

xcodebuild -project Nocthly.xcodeproj -scheme Nocthly -configuration Release \
  -derivedDataPath build/Release -destination 'generic/platform=macOS' \
  -skipMacroValidation -skipPackagePluginValidation \
  ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO \
  MARKETING_VERSION="$version" CURRENT_PROJECT_VERSION="${GITHUB_RUN_NUMBER:-1}" build | grep -E 'error:|warning: .*Nocthly|BUILD'

identity=-
if [ -n "${SIGNING_CERT_P12:-}" ]; then
  keychain="$RUNNER_TEMP/signing.keychain-db"
  password=$(uuidgen)
  security create-keychain -p "$password" "$keychain"
  security set-keychain-settings -lut 3600 "$keychain"
  security unlock-keychain -p "$password" "$keychain"
  base64 -d <<<"$SIGNING_CERT_P12" > "$RUNNER_TEMP/cert.p12"
  security import "$RUNNER_TEMP/cert.p12" -k "$keychain" -P "${SIGNING_CERT_PASSWORD:-}" -T /usr/bin/codesign
  rm "$RUNNER_TEMP/cert.p12"
  security set-key-partition-list -S apple-tool:,apple: -s -k "$password" "$keychain" > /dev/null
  security list-keychains -d user -s "$keychain" login.keychain-db
  identity=$(security find-identity -p codesigning "$keychain" | awk '/[0-9A-F]{40}/{print $2; exit}')
fi

# The hardened runtime only makes sense with a Developer ID: without a team, it would block our own frameworks.
options=()
timestamp=--timestamp=none
if [ "$identity" != - ] && security find-identity -p codesigning -v | grep -q "Developer ID Application"; then
  options=(--options runtime)
  timestamp=--timestamp
fi
find "$app/Contents" \( -name '*.framework' -o -name '*.dylib' \) -prune -print0 | while IFS= read -r -d '' item; do
  codesign --force --sign "$identity" ${options[@]+"${options[@]}"} "$timestamp" "$item"
done
[ -f "$app/Contents/MacOS/nocthly-bridge" ] && codesign --force --sign "$identity" ${options[@]+"${options[@]}"} "$timestamp" "$app/Contents/MacOS/nocthly-bridge"
codesign --force --sign "$identity" ${options[@]+"${options[@]}"} "$timestamp" --entitlements App/Resources/Nocthly.entitlements "$app"
codesign --verify --strict --verbose=2 "$app"
scripts/ci-media.sh "$app"

if [ -n "${NOTARY_KEY_P8:-}" ]; then
  printf '%s' "$NOTARY_KEY_P8" > "$RUNNER_TEMP/notary.p8"
  ditto -c -k --keepParent "$app" "$RUNNER_TEMP/notarize.zip"
  xcrun notarytool submit "$RUNNER_TEMP/notarize.zip" --wait \
    --key "$RUNNER_TEMP/notary.p8" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER"
  rm "$RUNNER_TEMP/notary.p8"
  xcrun stapler staple "$app"
fi

ditto -c -k --keepParent "$app" "dist/Nocthly-$version.zip"
staging=$(mktemp -d)
cp -R "$app" "$staging/"
ln -s /Applications "$staging/Applications"
hdiutil create -volname Nocthly -srcfolder "$staging" -format UDZO -ov "dist/Nocthly-$version.dmg" > /dev/null
(cd dist && shasum -a 256 -- * > SHA256SUMS.txt)
ls -la dist
