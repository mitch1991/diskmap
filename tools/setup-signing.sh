#!/bin/bash
# Stores everything GitHub Actions needs to sign and notarize Disk Map releases
# as repository secrets. Run it yourself in Terminal; it asks for your Apple ID
# app-specific password with hidden input and never prints any secret.
#
# Expects a Developer ID Application certificate and its private key:
#   ~/.diskmap-signing/developer_id.cer   (downloaded from developer.apple.com)
#   ~/.diskmap-signing/developer_id.key   (the key the signing request was made from)
# Optional: REPO=owner/name (default mitch1991/diskmap), DIR=<folder with the files>
set -euo pipefail
REPO="${REPO:-mitch1991/diskmap}"
DIR="${DIR:-$HOME/.diskmap-signing}"
CER="$DIR/developer_id.cer"; KEY="$DIR/developer_id.key"
SSL=/usr/bin/openssl   # macOS LibreSSL: makes .p12 files that macOS `security` can import

for f in "$CER" "$KEY"; do [ -f "$f" ] || { echo "Missing $f"; exit 1; }; done
command -v gh >/dev/null || { echo "Install the GitHub CLI first: brew install gh"; exit 1; }
gh auth status >/dev/null 2>&1 || { echo "Run: gh auth login"; exit 1; }

SUBJECT=$($SSL x509 -inform DER -in "$CER" -noout -subject)
IDENTITY=$(echo "$SUBJECT" | sed -nE 's/.*CN=([^,/]*Developer ID Application[^,/]*).*/\1/p' | sed 's/ *$//')
TEAM=$(echo "$IDENTITY" | sed -nE 's/.*\(([A-Z0-9]{10})\)$/\1/p')
[ -n "$IDENTITY" ] && [ -n "$TEAM" ] || { echo "Not a Developer ID Application certificate: $SUBJECT"; exit 1; }
[ "$($SSL x509 -inform DER -in "$CER" -noout -pubkey | $SSL md5)" = "$($SSL pkey -in "$KEY" -pubout | $SSL md5)" ] \
  || { echo "The certificate doesn't match the private key."; exit 1; }

echo "Repository: $REPO"
echo "Identity:   $IDENTITY"
echo "Team ID:    $TEAM"
echo

# 1) certificate + key as a password-protected .p12 (random password, never shown)
P12_PASS=$($SSL rand -base64 24)
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
$SSL x509 -inform DER -in "$CER" -out "$TMP/cert.pem"
$SSL pkcs12 -export -inkey "$KEY" -in "$TMP/cert.pem" -name "$IDENTITY" -passout "pass:$P12_PASS" -out "$TMP/cert.p12"
base64 -i "$TMP/cert.p12" | gh secret set MACOS_CERT_P12 -R "$REPO"
printf '%s' "$P12_PASS" | gh secret set MACOS_CERT_PASSWORD -R "$REPO"
printf '%s' "$IDENTITY"  | gh secret set MACOS_SIGN_IDENTITY -R "$REPO"
printf '%s' "$TEAM"      | gh secret set NOTARY_TEAM_ID -R "$REPO"

# 2) notarization login
echo
read -r -p "Apple ID email used for this developer account: " APPLE_ID
echo "Create an app-specific password at https://account.apple.com › Sign-In and Security › App-Specific Passwords"
read -r -s -p "App-specific password (hidden): " APP_PW; echo
[ -n "$APPLE_ID" ] && [ -n "$APP_PW" ] || { echo "Both are needed for notarization."; exit 1; }
printf '%s' "$APPLE_ID" | gh secret set NOTARY_APPLE_ID -R "$REPO"
printf '%s' "$APP_PW"   | gh secret set NOTARY_PASSWORD -R "$REPO"
unset APP_PW P12_PASS

# 3) optional: install the identity in your login keychain for local signed builds
read -r -p "Also install the certificate in your login keychain for local builds? [y/N] " yn
if [[ "$yn" =~ ^[Yy] ]]; then
  security import "$KEY" -k "$HOME/Library/Keychains/login.keychain-db" -T /usr/bin/codesign >/dev/null
  security import "$CER" -k "$HOME/Library/Keychains/login.keychain-db" >/dev/null
  security find-identity -v -p codesigning | grep "$TEAM" || true
fi

echo
gh secret list -R "$REPO"
echo "✓ Done. The next release tag (e.g. v1.0.1) will be signed and notarized."
echo "  Keep $DIR backed up somewhere safe (it holds your private key), or delete it once the secrets are set."
