#!/bin/bash
# What the Mac does with the secrets of another version of the app: a program with another signature must not read them,
# and must hear it at once, with no window. usage: ci-keychain.sh <nocthly-keys>
set -uo pipefail
program=${1:?usage: ci-keychain.sh <nocthly-keys>}
service=app.nocthly.ci.$$
work=$(mktemp -d)
failed=0
for version in one two; do
  cp "$program" "$work/$version"
  codesign --force --sign - --identifier "app.nocthly.$version" "$work/$version" 2>/dev/null
done
# A window would wait for somebody forever.
run() { perl -e 'alarm 20; exec @ARGV' "$work/$1" "$service" "$2" 2>&1 | tr '\n' ' '; }
check() {
  local found; found=$(run "$1" "$2")
  echo "$1 $2: $found"
  [[ "$found" == *"$3"* ]] || { echo "::error::keychain: $1 $2 should say \"$3\""; failed=1; }
}
check one old "items=first"
check two get "first=- second=-"
check one get "first=old second=-"
check one set "items=vault.1"
check one get "first=old second=value"
check two get "closed"
check two drop "items= "
check one get "first=- second=- items="
run one drop >/dev/null
rm -rf "$work"
exit $failed
