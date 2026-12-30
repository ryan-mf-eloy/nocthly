#!/bin/bash
# Creates a self-signed code-signing certificate, so that every build has the same identity and macOS
# can keep the permissions between updates. Run it once, on your Mac or on Linux. It uploads nothing.
set -euo pipefail
out=${1:-nocthly-signing.p12}
[ -e "$out" ] && { echo "$out already exists"; exit 1; }
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
password=$(openssl rand -hex 16)
openssl req -x509 -newkey rsa:2048 -sha256 -days 7300 -nodes -subj "/CN=Nocthly Self-Signed" \
  -keyout "$work/key.pem" -out "$work/cert.pem" \
  -addext "basicConstraints=critical,CA:false" -addext "keyUsage=critical,digitalSignature" \
  -addext "extendedKeyUsage=critical,codeSigning" 2>/dev/null
# macOS cannot import the default PKCS#12 encryption of OpenSSL 3.
legacy=(); openssl pkcs12 -help 2>&1 | grep -q -- -legacy && legacy=(-legacy)
openssl pkcs12 -export ${legacy[@]+"${legacy[@]}"} -inkey "$work/key.pem" -in "$work/cert.pem" -out "$out" -passout "pass:$password"
chmod 600 "$out"
cat <<MSG
Created $out. Keep it private and backed up: losing it resets the app's permissions.

Add two repository secrets on GitHub (Settings > Secrets and variables > Actions):
  SIGNING_CERT_P12       output of: base64 < $out
  SIGNING_CERT_PASSWORD  $password
MSG
