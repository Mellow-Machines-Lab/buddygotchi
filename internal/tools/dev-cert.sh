#!/bin/sh
# Makes the "Boop Dev" certificate that signs `make dev`'s app, in your login
# keychain, so macOS keeps Boop Dev's permissions from one build to the
# next (internal/tools/dev.sh). Once on each Mac, by its owner, not an
# agent: `make -C internal dev-cert`. It's self-signed and for code signing
# alone, nothing trusts it, and its key never leaves the keychain. To undo
# it, delete "Boop Dev" in Keychain Access.
#   KEYCHAIN=FILE   another keychain than the login one, for a test
set -eu
name="Boop Dev"
keychain=${KEYCHAIN:-$(security login-keychain | sed 's/^ *"//; s/"$//')}
if security find-identity -p codesigning "$keychain" | grep -q "\"$name\""; then
  echo "dev-cert: \"$name\" is already in $keychain"
  exit 0
fi
tmp=$(mktemp -d)
trap 'rm -rf "${tmp:?}"' EXIT
cat > "$tmp/cert.cnf" <<CONFIG
[req]
distinguished_name = name
x509_extensions = use
prompt = no
[name]
CN = $name
[use]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CONFIG
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$tmp/cert.cnf" \
  -keyout "$tmp/key.pem" -out "$tmp/cert.pem" 2>/dev/null
pass=$(/usr/bin/openssl rand -hex 16)
/usr/bin/openssl pkcs12 -export -inkey "$tmp/key.pem" -in "$tmp/cert.pem" -name "$name" \
  -out "$tmp/cert.p12" -passout "pass:$pass"
security import "$tmp/cert.p12" -k "$keychain" -P "$pass" -T /usr/bin/codesign >/dev/null
echo "dev-cert: made \"$name\" in $keychain"
echo "          The next make dev asks for your Mac's password, so codesign can use it: choose Always Allow."
