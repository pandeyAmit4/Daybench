#!/bin/zsh
# Creates a self-signed "Daybench Local Signing" code-signing identity in its own keychain.
# Signing every build with the same identity lets macOS keep privacy grants (Full Disk Access,
# Screen Recording) across rebuilds. Ad-hoc signatures change each build and lose them.
# Run once per Mac. Nothing here leaves your machine.
set -euo pipefail
NAME="Daybench Local Signing"
DIR="$HOME/Library/Application Support/Daybench/Signing"
KEYCHAIN="$DIR/daybench-signing.keychain-db"
PASS="daybench"
if [[ -f "$KEYCHAIN" ]]; then echo "Already set up: $KEYCHAIN"; exit 0; fi
mkdir -p "$DIR"; cd "$DIR"
cat > cert.cnf <<CNF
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
CNF
/usr/bin/openssl req -x509 -newkey rsa:2048 -keyout key.pem -out cert.pem -days 3650 -nodes -config cert.cnf >/dev/null 2>&1
/usr/bin/openssl pkcs12 -export -out id.p12 -inkey key.pem -in cert.pem -passout pass:$PASS -name "$NAME"
security create-keychain -p $PASS "$KEYCHAIN"
security set-keychain-settings "$KEYCHAIN"
security unlock-keychain -p $PASS "$KEYCHAIN"
security import id.p12 -k "$KEYCHAIN" -P $PASS -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k $PASS "$KEYCHAIN" >/dev/null 2>&1
rm -f key.pem id.p12 cert.cnf
echo "Created $NAME in $KEYCHAIN"
