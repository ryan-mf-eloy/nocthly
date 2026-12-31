#!/bin/bash
# Builds Nocthly.app with the committed Xcode project.
set -uo pipefail
cd "$(dirname "$0")/.."
mkdir -p artifacts/logs
xcodebuild -project Nocthly.xcodeproj -scheme Nocthly -configuration Release \
  -derivedDataPath build/DerivedData -destination 'platform=macOS,arch=arm64' \
  -skipMacroValidation -skipPackagePluginValidation build \
  > artifacts/logs/app.log 2>&1
status=$?
grep -E 'error:|BUILD (SUCCEEDED|FAILED)' artifacts/logs/app.log | sort -u | head -100
[ "$status" -eq 0 ] || exit "$status"
app=build/DerivedData/Build/Products/Release/Nocthly.app
codesign -d -r- "$app" 2>&1 || true
lipo -archs "$app/Contents/MacOS/Nocthly"
scripts/ci-media.sh "$app" || exit 1
ditto -c -k --keepParent "$app" artifacts/Nocthly.app.zip
