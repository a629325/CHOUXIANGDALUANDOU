
#!/bin/bash
set -euo pipefail
umask 077

: "${P12_BASE64:?Missing IOS_P12_BASE64}"
: "${PROFILE_BASE64:?Missing IOS_PROFILE_BASE64}"
: "${P12_PASSWORD?Missing IOS_P12_PASSWORD}"

tmp=$(mktemp -d)
keychain="$tmp/sign.keychain-db"

cleanup() {
    security delete-keychain "$keychain" >/dev/null 2>&1 || true
    rm -rf "$tmp"
}
trap cleanup EXIT

echo "[1/8] Decoding certificate and profile"

printf '%s' "$P12_BASE64" | base64 -D > "$tmp/cert.p12"
printf '%s' "$PROFILE_BASE64" | base64 -D > "$tmp/profile.mobileprovision"

echo "[2/8] Checking P12 password and format"

OPENSSL=openssl

if command -v brew >/dev/null 2>&1; then
    candidate="$(brew --prefix openssl@3 2>/dev/null || true)/bin/openssl"
    if [ -x "$candidate" ]; then
        OPENSSL="$candidate"
    fi
fi

legacy=()

if "$OPENSSL" pkcs12 \
    -in "$tmp/cert.p12" \
    -passin env:P12_PASSWORD \
    -noout > "$tmp/check.log" 2>&1; then

    echo "P12 password verified successfully"

elif "$OPENSSL" pkcs12 -legacy \
    -in "$tmp/cert.p12" \
    -passin env:P12_PASSWORD \
    -noout > "$tmp/legacy.log" 2>&1; then

    legacy=(-legacy)
    echo "Legacy P12 format detected"

else
    echo "::error::Cannot decrypt P12. Check password and Base64 certificate."
    exit 1
fi

echo "[3/8] Checking provisioning profile"

echo "SIGN SCRIPT V3"
echo "Checking provisioning profile"

wc -c < "$tmp/profile.mobileprovision"
shasum -a 256 "$tmp/profile.mobileprovision"

if ! security cms -D \
    -i "$tmp/profile.mobileprovision" \
    > "$tmp/profile.plist"; then

    echo "Trying OpenSSL CMS decoder"

    openssl cms -verify \
        -inform DER \
        -in "$tmp/profile.mobileprovision" \
        -noverify \
        -out "$tmp/profile.plist"
fi

echo "Profile decoded successfully"

python3 - "$tmp" <<'PY'
import plistlib
import sys
import datetime
import pathlib
import hashlib

p = pathlib.Path(sys.argv[1])
d = plistlib.loads((p / 'profile.plist').read_bytes())
e = d['Entitlements']

expiry = d['ExpirationDate']
if expiry.tzinfo is None:
    expiry = expiry.replace(tzinfo=datetime.timezone.utc)

assert expiry > datetime.datetime.now(
    datetime.timezone.utc
), 'Expired profile'

assert e['application-identifier'] == \
    'ZLYC2CX95C.app.peach1025.ursamajor9745', \
    'Wrong application identifier'

assert d.get('ProvisionedDevices'), \
    'No authorized devices'

(p / 'entitlements.plist').write_bytes(
    plistlib.dumps(e)
)

(p / 'fingerprints').write_text(
    '\n'.join(
        hashlib.sha1(c).hexdigest().upper()
        for c in d['DeveloperCertificates']
    )
)

print('Provisioning profile verified')
PY

echo "[4/8] Creating temporary keychain"

pw=$("$OPENSSL" rand -hex 24)

security create-keychain -p "$pw" "$keychain"
security unlock-keychain -p "$pw" "$keychain"
security set-keychain-settings -lut 21600 "$keychain"

echo "[5/8] Importing signing certificate"

if security import "$tmp/cert.p12" \
    -k "$keychain" \
    -P "$P12_PASSWORD" \
    -T /usr/bin/codesign; then

    echo "Original certificate imported"

else
    echo "Direct import failed. Repacking P12..."

    "$OPENSSL" pkcs12 ${legacy[@]+"${legacy[@]}"} \
        -in "$tmp/cert.p12" \
        -passin env:P12_PASSWORD \
        -nodes \
        -out "$tmp/cert.pem"

    export REPACK_PASSWORD
    REPACK_PASSWORD=$("$OPENSSL" rand -hex 24)

    "$OPENSSL" pkcs12 -export \
        -in "$tmp/cert.pem" \
        -out "$tmp/compatible.p12" \
        -passout env:REPACK_PASSWORD \
        -keypbe PBE-SHA1-3DES \
        -certpbe PBE-SHA1-3DES \
        -macalg sha1

    security import "$tmp/compatible.p12" \
        -k "$keychain" \
        -P "$REPACK_PASSWORD" \
        -T /usr/bin/codesign

    rm -f "$tmp/cert.pem" "$tmp/compatible.p12"
    unset REPACK_PASSWORD

    echo "Compatible certificate imported"
fi

security set-key-partition-list \
    -S apple-tool:,apple: \
    -s -k "$pw" "$keychain" >/dev/null

echo "[6/8] Checking certificate identity"

identity=$(
    security find-identity -v -p codesigning "$keychain" |
    awk '{print $2}' |
    grep -Fxf "$tmp/fingerprints" |
    sed -n '1p' || true
)

: "${identity:?Certificate does not match profile or is not valid}"

echo "[7/8] Signing application"

app=Payload/App.app

test -d "$app" || {
    echo "::error::App.app not found"
    exit 1
}

cp "$tmp/profile.mobileprovision" \
    "$app/embedded.mobileprovision"

while IFS= read -r -d '' item; do
    codesign --force \
        --sign "$identity" \
        --keychain "$keychain" \
        --timestamp=none "$item"
done < <(
    find "$app" -depth \
        \( -name '*.framework' -o -name '*.dylib' \) \
        -print0
)

codesign --force \
    --sign "$identity" \
    --keychain "$keychain" \
    --timestamp=none \
    --entitlements "$tmp/entitlements.plist" \
    "$app"

echo "[8/8] Verifying and exporting IPA"

codesign --verify --deep --strict "$app"

mkdir -p output
rm -f output/HuiBrawl-2.3.1-alpha-signed.ipa

zip -qry \
    output/HuiBrawl-2.3.1-alpha-signed.ipa \
    Payload

echo "Signed IPA generated successfully"
