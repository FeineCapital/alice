#!/bin/bash
# Makes a signing certificate for Alice in your login keychain. Run it once, before the first build.
# With it, macOS remembers the permissions you give Alice when you update. It is only used on this Mac.
set -euo pipefail
NAME="Alice Local Signing"
security find-identity -p codesigning | grep -q "$NAME" && { echo "You already have it."; exit; }
D=$(mktemp -d); trap 'rm -f "$D"/*; rmdir "$D"' EXIT; umask 077
printf '[req]\ndistinguished_name=dn\nx509_extensions=v3\nprompt=no\n[dn]\nCN=%s\n[v3]\nbasicConstraints=critical,CA:false\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=critical,codeSigning\n' "$NAME" > "$D/c.cnf"
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$D/c.cnf" -keyout "$D/k.pem" -out "$D/c.pem" 2>/dev/null
PW=$(/usr/bin/openssl rand -hex 16); export PW
/usr/bin/openssl pkcs12 -export -inkey "$D/k.pem" -in "$D/c.pem" -name "$NAME" -out "$D/i.p12" -passout env:PW
security import "$D/i.p12" -k "$HOME/Library/Keychains/login.keychain-db" -P "$PW" -T /usr/bin/codesign
echo "Done. Now run ./build.sh"
