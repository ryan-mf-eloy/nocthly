#!/bin/bash
# Sends a disk image to Apple's notary service, waits, and keeps its log. Fails when Apple does not accept it.
# https://developer.apple.com/documentation/security/customizing-the-notarization-workflow
# usage: notarize.sh <file.dmg>, with NOTARY_KEY_P8, NOTARY_KEY_ID and NOTARY_ISSUER
set -euo pipefail
file=${1:?usage: notarize.sh <file.dmg>}
: "${NOTARY_KEY_P8:?}" "${NOTARY_KEY_ID:?}" "${NOTARY_ISSUER:?}"
logs=${LOGS:-artifacts/logs}
mkdir -p "$logs"
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
(umask 077; printf '%s\n' "$NOTARY_KEY_P8" > "$work/key.p8")
credentials=(--key "$work/key.p8" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER")
answer() { python3 -c 'import json, sys; print(json.load(open(sys.argv[1])).get(sys.argv[2], ""))' "$work/answer.json" "$1"; }

ended=0
xcrun notarytool submit "$file" "${credentials[@]}" --wait --output-format json > "$work/answer.json" || ended=$?
cat "$work/answer.json"; echo
id=$(answer id) || { echo "FAILED: Apple gave no answer that can be read" >&2; exit 1; }
# Apple asks to read it also when all went well: it may have warnings.
if [ -n "$id" ] && xcrun notarytool log "$id" "${credentials[@]}" "$logs/notary.json"; then cat "$logs/notary.json"; echo; fi
# The end of the command alone does not tell whether it was accepted.
status=$(answer status)
[ "$ended" -eq 0 ] && [ "$status" = Accepted ] || { echo "FAILED: the notary service answered '$status'" >&2; exit 1; }
