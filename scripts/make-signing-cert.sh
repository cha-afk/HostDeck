#!/bin/bash
# One-time: makes a self-signed "HostDeck Local Signing" certificate that scripts/bundle.sh signs with.
# Why: macOS Keychain "Always Allow" trusts the app's signature. Ad-hoc builds get a new signature every
# build, so every saved password asks again after each update. A fixed certificate keeps the same identity.
# Keep ~/.hostdeck-signing safe (back up identity.p12): a new certificate means one more round of prompts.
set -euo pipefail
D="$HOME/.hostdeck-signing"
if [ -f "$D/signing.keychain-db" ]; then echo "Already set up in $D"; exit 0; fi
mkdir -p "$D"; chmod 700 "$D"; cd "$D"
PW=$(openssl rand -hex 16); echo "$PW" > password; chmod 600 password
cat > cert.cnf <<'CNF'
[req]
distinguished_name=dn
x509_extensions=ext
prompt=no
[dn]
CN=HostDeck Local Signing
[ext]
basicConstraints=critical,CA:false
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning
CNF
openssl req -x509 -newkey rsa:2048 -nodes -keyout key.pem -out cert.pem -days 7300 -config cert.cnf 2>/dev/null
openssl pkcs12 -export -inkey key.pem -in cert.pem -out identity.p12 -passout "pass:$PW" -legacy 2>/dev/null \
    || openssl pkcs12 -export -inkey key.pem -in cert.pem -out identity.p12 -passout "pass:$PW"
rm key.pem cert.cnf; chmod 600 identity.p12
security create-keychain -p "$PW" "$D/signing.keychain-db"
security set-keychain-settings "$D/signing.keychain-db"   # no auto-lock timeout
security unlock-keychain -p "$PW" "$D/signing.keychain-db"
security import identity.p12 -k "$D/signing.keychain-db" -P "$PW" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple: -s -k "$PW" "$D/signing.keychain-db" >/dev/null
openssl x509 -in cert.pem -noout -fingerprint -sha1 | sed 's/.*=//; s/://g' > sha1
echo "Created $D (certificate $(cat sha1)). Back up $D/identity.p12 and $D/password."
