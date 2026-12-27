#!/usr/bin/env bash
# ABOUTME: Creates a trusted self-signed local code-signing certificate ("Dockyard Local").
# ABOUTME: Prevents macOS TCC, Keychain, and 1Password from resetting permissions on rebuilds.

set -euo pipefail

CERT_NAME="${DY_LOCAL_SIGN_IDENTITY:-Dockyard Local}"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

if [ ! -f "$KEYCHAIN" ]; then
  KEYCHAIN="$HOME/Library/Keychains/login.keychain"
fi

if security find-identity -v -p codesigning 2>/dev/null | grep -Fq "\"$CERT_NAME\""; then
  echo "==> Code-signing certificate '$CERT_NAME' is already installed and valid."
  echo "    Rebuild and install with: ./scripts/dev.sh install"
  exit 0
fi

# Prefer macOS system LibreSSL so PKCS#12 output is always compatible with `security import`.
if [ -x /usr/bin/openssl ]; then
  OPENSSL_BIN=/usr/bin/openssl
else
  OPENSSL_BIN=$(command -v openssl || true)
fi

if [ -z "$OPENSSL_BIN" ]; then
  echo "Error: openssl is required to generate a local code-signing certificate." >&2
  exit 1
fi

TMP_DIR=$(mktemp -d)
chmod 700 "$TMP_DIR"
trap 'rm -rf "$TMP_DIR"' EXIT

cat > "$TMP_DIR/codesign.cnf" <<EOF
[req]
distinguished_name = dn
x509_extensions = codesign
prompt = no

[dn]
CN = $CERT_NAME

[codesign]
basicConstraints = critical,CA:FALSE
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
subjectKeyIdentifier = hash
EOF

echo "==> Generating self-signed code-signing certificate '$CERT_NAME'..."
"$OPENSSL_BIN" req -x509 -newkey rsa:2048 -nodes \
  -keyout "$TMP_DIR/key.pem" \
  -out "$TMP_DIR/cert.pem" \
  -days 3650 \
  -config "$TMP_DIR/codesign.cnf" 2>/dev/null

P12_PASS=$("$OPENSSL_BIN" rand -hex 16)
"$OPENSSL_BIN" pkcs12 -export \
  -inkey "$TMP_DIR/key.pem" \
  -in "$TMP_DIR/cert.pem" \
  -out "$TMP_DIR/cert.p12" \
  -passout "pass:$P12_PASS"

echo "==> Importing '$CERT_NAME' into login keychain..."
security import "$TMP_DIR/cert.p12" \
  -k "$KEYCHAIN" \
  -P "$P12_PASS" \
  -T /usr/bin/codesign \
  -T /usr/bin/security

echo "==> Trusting '$CERT_NAME' for code signing (macOS may prompt for your password or Touch ID)..."
security add-trusted-cert -r trustRoot -p codeSign -k "$KEYCHAIN" "$TMP_DIR/cert.pem"

if security find-identity -v -p codesigning 2>/dev/null | grep -Fq "\"$CERT_NAME\""; then
  echo ""
  echo "==> Ready! '$CERT_NAME' is now available for local Dockyard builds."
  echo "    Next step: run './scripts/dev.sh install' (or './scripts/dev.sh br' for Debug)."
  echo "    After granting macOS permissions once, they will persist across rebuilds and updates."
else
  echo "Warning: '$CERT_NAME' was imported, but 'security find-identity -v -p codesigning' did not list it yet." >&2
  echo "         Open Keychain Access, find '$CERT_NAME', and set Trust -> Code Signing to 'Always Trust'." >&2
  exit 1
fi
