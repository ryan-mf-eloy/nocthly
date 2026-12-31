#!/bin/bash
# Tries the release scripts with programs of Apple that only pretend, so also the steps that need secrets are known to
# work: what is signed, in which order and how, and what happens when something is refused. Runs anywhere, also on Linux.
set -uo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
bin=$work/bin; project=$work/project; export CALLS=$work/calls
mkdir -p "$bin" "$project/App/Resources"
cp -R "$root/scripts" "$project/"; cp "$root/project.yml" "$project/"; cp "$root/App/Resources/Nocthly.entitlements" "$project/App/Resources/"
failures=0

tool() { { echo '#!/bin/bash'; echo "echo \"$1 \$*\" >> \"\$CALLS\""; cat; } > "$bin/$1"; chmod +x "$bin/$1"; }
tool xcodebuild <<'T'
[ -z "${SIGNING_CERT_P12:-}${SIGNING_CERT_PASSWORD:-}${NOTARY_KEY_P8:-}${NOTARY_KEY_ID:-}${NOTARY_ISSUER:-}" ] || { echo "the build sees the secrets"; exit 1; }
for word in "$@"; do [ "${last:-}" != -xcconfig ] || sed 's/^/xcconfig /' "$word" >> "$CALLS"; last=$word; done
app=build/Release/Build/Products/Release/Nocthly.app/Contents
mkdir -p "$app/MacOS" "$app/Resources" "$app/Frameworks/MediaRemoteAdapter.framework/Versions/A"
touch "$app/MacOS/Nocthly" "$app/MacOS/nocthly-bridge" "$app/Resources/mediaremote-adapter.pl" ${EXTRA_CODE:+"$app/Resources/$EXTRA_CODE"}
touch "$app/Frameworks/MediaRemoteAdapter.framework/Versions/A/MediaRemoteAdapter"
T
tool file <<'T'
case ${*: -1} in */MacOS/*|*/MediaRemoteAdapter|*.dylib) echo "Mach-O 64-bit";; *) echo text;; esac
T
tool otool <<'T'
printf 'Nocthly:\n\t/System/Library/Frameworks/AppKit.framework/AppKit (compatibility version 45.0.0)\n\t/usr/lib/libSystem.B.dylib (compatibility version 1.0.0)\n'
[ -z "${LINKED:-}" ] || printf '\t%s (compatibility version 1.0.0)\n' "$LINKED"
T
tool codesign <<'T'
case $* in *--entitlements\ -*) cat App/Resources/Nocthly.entitlements;; *--display*) echo "flags=0x10002(adhoc,runtime)" >&2;; esac
T
tool security <<'T'
case $1 in
  find-identity) [ -z "${CERTIFICATE:-}" ] || echo "  1) 0123456789ABCDEF0123456789ABCDEF01234567 \"$CERTIFICATE\"";;
  list-keychains) [ $# -gt 3 ] || echo '    "/Users/me/login.keychain-db"';;
esac
T
tool xcrun <<'T'
case "$1 $2" in
  "notarytool submit") echo "{\"id\":\"abc\",\"status\":\"$ANSWER\"}";;
  "notarytool log") echo '{"issues":null}' > "${*: -1}";;
esac
T
tool ditto <<'T'
[ "$1" != -c ] || { touch "${*: -1}"; exit 0; }
cp -R "$1" "$2"
T
tool hdiutil <<'T'
touch "${*: -1}"
T
tool uuidgen <<< 'echo password'
tool spctl <<< ''
tool shasum <<< 'echo sums'

run() { # run <name> <expected end: ok or refused> [variables ...]
  name=$1; : > "$CALLS"; ended=ok
  (cd "$project" && env PATH="$bin:$PATH" "${@:3}" scripts/release.sh "${VERSION-}") > "$work/log" 2>&1 || ended=refused
  [ "$ended" = "$2" ] || { echo "FAILED: $name was $ended"; cat "$work/log"; failures=$((failures + 1)); }
}
expect() { grep -qE -- "$1" "$CALLS" || { echo "FAILED: $name: no '$1' in"; cat "$CALLS"; failures=$((failures + 1)); }; }
never() { ! grep -qE -- "$1" "$CALLS" || { echo "FAILED: $name: '$1' was called"; failures=$((failures + 1)); }; }
in_order() {
  line=0
  for pattern in "$@"; do
    next=$(grep -nE -- "$pattern" "$CALLS" | awk -F: -v after="$line" '$1 > after { print $1; exit }')
    [ -n "$next" ] || { echo "FAILED: $name: '$pattern' is missing or out of order in"; cat "$CALLS"; failures=$((failures + 1)); return; }
    line=$next
  done
}

run "without secrets" ok
in_order "^xcodebuild .*MARKETING_VERSION=[0-9.]+ " \
  "^codesign --force --sign - --timestamp=none [^ ]*MediaRemoteAdapter.framework$" \
  "^codesign --force --sign - .*--options runtime --identifier app.nocthly.bridge .*nocthly-bridge$" \
  "^codesign --force --sign - .*--options runtime --entitlements .*Nocthly.app$" "^hdiutil create .*UDZO" "^ditto -c -k .*zip$"
never "^xcrun|^spctl|Nocthly.app.dmg|^xcconfig"

run "with the names of the services" ok GOOGLE_CLIENT_ID=1-a.apps.googleusercontent.com MICROSOFT_CLIENT_ID= GH_CLIENT_ID=Ov23liA
expect "^xcconfig GOOGLE_CLIENT_ID = 1-a.apps.googleusercontent.com$"; expect "^xcconfig GH_CLIENT_ID = Ov23liA$"; never "^xcconfig MICROSOFT|^xcodebuild .*googleusercontent"

secrets=(SIGNING_CERT_P12=eA== SIGNING_CERT_PASSWORD=x NOTARY_KEY_P8=k NOTARY_KEY_ID=i NOTARY_ISSUER=s)
apple="Developer ID Application: Someone (TEAM)"
VERSION=1.2.3 run "with a Developer ID" ok "${secrets[@]}" CERTIFICATE="$apple" ANSWER=Accepted
in_order "^security import" "^xcodebuild .*MARKETING_VERSION=1.2.3 " "^codesign .*--timestamp [^ ]*framework$" "^codesign .*--entitlements .*Nocthly.app$" \
  "^hdiutil create .*Nocthly-1.2.3.dmg" "^codesign .*--timestamp .*1.2.3.dmg$" "^xcrun notarytool submit .*dmg" "^xcrun notarytool log abc" \
  "^xcrun stapler staple .*dmg" "^xcrun stapler staple .*app" "^spctl .*dmg" "^ditto -c -k .*zip$"

run "refused by Apple" refused "${secrets[@]}" CERTIFICATE="$apple" ANSWER=Invalid
expect "^xcrun notarytool log abc"; never "stapler|^ditto -c"
run "with a certificate of one's own" ok "${secrets[@]:0:2}" CERTIFICATE="Nocthly Self-Signed"
expect "^codesign --force --sign 0123456789ABCDEF0123456789ABCDEF01234567 --timestamp=none .*--options runtime"; never "^xcrun|^codesign .*dmg$"
run "a key of the notary without a Developer ID" refused "${secrets[@]}" CERTIFICATE="Nocthly Self-Signed"
never "^xcodebuild"
run "a certificate without its key" refused "${secrets[@]:0:2}"
never "^xcodebuild"
run "code that nobody signs" refused EXTRA_CODE=new.dylib
never "^hdiutil create"
run "a library of others" refused LINKED=@rpath/Other.framework/Other
never "^hdiutil create"
VERSION=1.0-beta run "a version macOS does not accept" refused
never "^xcodebuild"

[ "$failures" -eq 0 ] && echo "The release scripts do what they say."
exit "$((failures > 0))"
