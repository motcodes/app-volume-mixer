#!/usr/bin/env bash
# Creates the self-signed "App Volume Mixer Signing" code-signing identity in the login keychain.
# build.sh signs with it when present. A stable signing identity keeps macOS privacy permissions
# (audio capture) across updates; ad-hoc signatures change with every build.
# Run once per maintainer Mac. Re-creating it changes the signature, so users get one more permission prompt.
set -euo pipefail

name="App Volume Mixer Signing"
if security find-certificate -c "$name" >/dev/null 2>&1; then
  echo "\"$name\" already exists in the keychain."
  exit 0
fi

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/cfg" <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $name
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
EOF
openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$tmp/cfg" \
  -keyout "$tmp/key.pem" -out "$tmp/cert.pem" 2>/dev/null
password="$(uuidgen)"
openssl pkcs12 -export -legacy -name "$name" -inkey "$tmp/key.pem" -in "$tmp/cert.pem" \
  -out "$tmp/identity.p12" -passout "pass:$password"
# -T lets codesign use the key without a keychain prompt.
security import "$tmp/identity.p12" -k "$HOME/Library/Keychains/login.keychain-db" -P "$password" -T /usr/bin/codesign
echo "Created \"$name\". Back it up from Keychain Access (export as .p12) to sign future releases on another Mac."
