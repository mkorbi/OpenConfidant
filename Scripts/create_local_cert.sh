#!/usr/bin/env bash
#
# Create a self-signed code-signing identity in your login keychain so that
# OpenConfidant keeps its Accessibility / Input-Monitoring permissions across
# rebuilds. Ad-hoc ("-") signing changes every build, which makes macOS forget
# the grants; a stable identity fixes that.
#
# Run once:  Scripts/create_local_cert.sh
# Then:      SIGN_IDENTITY="OpenConfidant Local Signing" Scripts/package.sh --install
#
# This creates a LOCAL-ONLY identity. It is NOT an Apple Developer ID and will
# not let other people open the app without a Gatekeeper warning — it only
# stabilises permissions on your own Mac.
#
set -euo pipefail

NAME="${1:-OpenConfidant Local Signing}"

if security find-identity -v -p codesigning 2>/dev/null | grep -q "$NAME"; then
  echo "✓ Identity '$NAME' already exists."
  exit 0
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

openssl req -x509 -newkey rsa:2048 -keyout "$TMP/key.pem" -out "$TMP/cert.pem" \
  -days 3650 -nodes -subj "/CN=$NAME" \
  -addext "keyUsage=critical,digitalSignature" \
  -addext "extendedKeyUsage=critical,codeSigning" >/dev/null 2>&1

openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
  -out "$TMP/id.p12" -passout pass:oc -name "$NAME" >/dev/null 2>&1

security import "$TMP/id.p12" -k "$HOME/Library/Keychains/login.keychain-db" \
  -P oc -T /usr/bin/codesign

echo "✓ Created signing identity '$NAME'."
echo
echo "Next:  SIGN_IDENTITY=\"$NAME\" Scripts/package.sh --install"
echo "The first codesign may pop a keychain prompt — click 'Always Allow'."
