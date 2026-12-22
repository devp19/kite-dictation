#!/bin/sh
# Makes the certificate that every release is signed with. Once, ever: macOS keeps the permissions people gave Kite, and Kite accepts
# an update, only while the signature stays the same. Keep a copy of the folder somewhere safe, and out of the repository.
#   tools/certificate.sh [folder]      ~/.kite-release unless said otherwise. Prints the line that release.sh checks.
set -eu
umask 077
to=${1:-$HOME/.kite-release}
[ ! -e "$to" ] || { echo "$to is there already." >&2; exit 1; }
# codesign only looks in the keychains of a home folder's list. This one gets its own, so yours stays as it is.
mkdir -p "$to/home/Library/Keychains" "$to/home/Library/Preferences"
to=$(cd "$to" && pwd -P)
chain=$to/home/Library/Keychains/kite.keychain-db
/usr/bin/openssl rand -hex 24 > "$to/password"
password=$(cat "$to/password")
printf '[req]\ndistinguished_name=d\nx509_extensions=x\nprompt=no\n[d]\nCN=Kite\n[x]\nbasicConstraints=critical,CA:false\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=critical,codeSigning\n' > "$to/request"
/usr/bin/openssl req -x509 -newkey rsa:3072 -nodes -days 7300 -config "$to/request" -keyout "$to/key" -out "$to/kite.crt" 2> /dev/null
/usr/bin/openssl pkcs12 -export -inkey "$to/key" -in "$to/kite.crt" -name Kite -passout "file:$to/password" -out "$to/kite.p12"
rm "$to/key" "$to/request"    # the key is in kite.p12
security create-keychain -p "$password" "$chain"
security set-keychain-settings "$chain"
security import "$to/kite.p12" -k "$chain" -P "$password" -T /usr/bin/codesign > /dev/null
security set-key-partition-list -S apple-tool:,apple: -s -k "$password" "$chain" > /dev/null
HOME=$to/home security list-keychains -d user -s "$chain"
echo "certificate leaf = H\"$(/usr/bin/openssl x509 -in "$to/kite.crt" -noout -fingerprint -sha1 | sed 's/.*=//; s/://g' | tr A-F a-f)\""
