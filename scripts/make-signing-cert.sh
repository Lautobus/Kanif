#!/bin/zsh
# Creates, once, the personal code-signing certificate "Lautobus Apps" in the login keychain,
# shared by all your own apps (each app keeps its own permissions).
# Signing every build with it lets macOS recognize the app across updates, so permissions
# (Screen Recording…) are granted once. It is only valid on this Mac; nothing is sent anywhere.
set -euo pipefail
# macOS's own LibreSSL: its .p12 files import into the keychain (OpenSSL 3 ones may not).
NAME="Lautobus Apps"

if security find-identity -p codesigning | grep -q "\"$NAME\""; then
  echo "✓ The certificate \"$NAME\" already exists."
  exit 0
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cat > "$WORK/cert.cnf" <<EOF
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
EOF

/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$WORK/cert.cnf" \
  -keyout "$WORK/key.pem" -out "$WORK/cert.pem" 2>/dev/null
PASS="$(/usr/bin/openssl rand -hex 12)"
/usr/bin/openssl pkcs12 -export -inkey "$WORK/key.pem" -in "$WORK/cert.pem" -name "$NAME" \
  -out "$WORK/identity.p12" -passout "pass:$PASS"
security import "$WORK/identity.p12" -k "$HOME/Library/Keychains/login.keychain-db" -P "$PASS" \
  -T /usr/bin/codesign

echo "✓ Certificate \"$NAME\" created in the login keychain."
echo "  On the first signature, macOS may ask for access to the key: choose Always Allow."
