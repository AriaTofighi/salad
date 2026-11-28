#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Creates the long-lived self-signed "Salad Code Signing" certificate (PLAN.md §7.1)
# and imports it into your login keychain so `Scripts/bundle.sh` can sign with it.
#
# Why: macOS ties Accessibility permission to the app's signature. Signing every
# build and release with this one certificate keeps permission across updates.
#
# Run this ONCE, on the maintainer's machine. Then back up the .p12 it writes
# (password manager or offline storage) and add it to GitHub Actions secrets for
# releases. Losing it forces every user to re-grant Accessibility once.
#
# Usage: Scripts/create-signing-cert.sh [output-dir]   (default: ~/salad-signing)

set -euo pipefail

NAME="Salad Code Signing"
OUT="${1:-$HOME/salad-signing}"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"
# macOS's own LibreSSL writes a .p12 that Keychain always imports; a Homebrew OpenSSL 3 on PATH may not.
OPENSSL=/usr/bin/openssl

if security find-identity -p codesigning 2>/dev/null | grep -q "\"$NAME\""; then
  echo "\"$NAME\" already exists in your keychain. Nothing to do."
  exit 0
fi

mkdir -p "$OUT"
chmod 700 "$OUT"
cd "$OUT"

if [[ -e salad-signing.p12 ]]; then
  echo "error: $OUT/salad-signing.p12 already exists. Import it instead of creating a new certificate:" >&2
  echo "  security import \"$OUT/salad-signing.p12\" -k \"$KEYCHAIN\" -T /usr/bin/codesign" >&2
  exit 1
fi

cat > openssl.cnf <<'EOF'
[ req ]
distinguished_name = dn
x509_extensions    = ext
prompt             = no
[ dn ]
CN = Salad Code Signing
[ ext ]
basicConstraints     = critical, CA:false
keyUsage             = critical, digitalSignature
extendedKeyUsage     = critical, codeSigning
subjectKeyIdentifier = hash
EOF

# 10-year validity: the certificate must outlive many releases.
"$OPENSSL" req -x509 -newkey rsa:3072 -sha256 -days 3650 -nodes \
  -config openssl.cnf -keyout key.pem -out cert.pem

read -r -s -p "Choose a password for the .p12 backup: " P12_PASSWORD; echo
"$OPENSSL" pkcs12 -export -inkey key.pem -in cert.pem -name "$NAME" \
  -out salad-signing.p12 -passout "pass:$P12_PASSWORD"

security import salad-signing.p12 -k "$KEYCHAIN" -P "$P12_PASSWORD" -T /usr/bin/codesign
unset P12_PASSWORD

rm -f key.pem openssl.cnf
chmod 600 salad-signing.p12 cert.pem

echo
echo "Done. \"$NAME\" is in your login keychain."
echo "Back up $OUT/salad-signing.p12 and its password somewhere safe. Never commit it."
echo "Certificate SHA-1 (used to pin the designated requirement):"
"$OPENSSL" x509 -in cert.pem -noout -fingerprint -sha1
