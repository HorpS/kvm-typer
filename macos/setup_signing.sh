#!/bin/bash
# Run ONCE, on the maintainer's Mac. Creates the certificate that every Mac release is signed with,
# so macOS recognizes a new version as the same app and keeps its Accessibility permission.
#
# The certificate is free and self-made: it does not remove the "can't verify the app" message.
# It is stored in your login keychain (your backup, and used by build.sh) and, encrypted,
# in this repository's GitHub Actions secrets (used by the release build). Nothing is written to the repo.
set -euo pipefail
cd "$(dirname "$0")"
NAME="KVM Typer Signing"
OPENSSL=/usr/bin/openssl   # the system one makes files that the macOS keychain can read

if security find-certificate -c "$NAME" >/dev/null 2>&1; then
  echo "\"$NAME\" is already in your keychain. Making a new one would reset everyone's permission, so nothing was changed."
  exit 1
fi
if gh secret list | grep -q '^MACOS_CERT_P12'; then
  echo "This repository already has a signing certificate, so nothing was changed."
  exit 1
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
umask 077
export P12_PASS="$($OPENSSL rand -hex 24)"

cat > "$TMP/cert.conf" <<CONF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CONF
$OPENSSL req -x509 -newkey rsa:2048 -sha256 -nodes -days 7300 -config "$TMP/cert.conf" \
  -keyout "$TMP/key.pem" -out "$TMP/cert.pem" 2>/dev/null
$OPENSSL pkcs12 -export -name "$NAME" -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
  -out "$TMP/signing.p12" -passout env:P12_PASS

security import "$TMP/signing.p12" -P "$P12_PASS" -T /usr/bin/codesign ${KEYCHAIN:+-k "$KEYCHAIN"} >/dev/null
echo "==> Certificate saved in your keychain"

if [[ "${1:-}" != "--no-github" ]]; then
  base64 < "$TMP/signing.p12" | gh secret set MACOS_CERT_P12
  printf %s "$P12_PASS" | gh secret set MACOS_CERT_PASSWORD
  echo "==> Certificate saved in GitHub Actions secrets"
fi
echo "Done."
