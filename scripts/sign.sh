#!/bin/bash
set -euo pipefail
: "${P12_BASE64:?Missing IOS_P12_BASE64}" "${PROFILE_BASE64:?Missing IOS_PROFILE_BASE64}" "${P12_PASSWORD?Missing IOS_P12_PASSWORD}"
tmp=$(mktemp -d)
keychain="$tmp/sign.keychain-db"
cleanup(){ security delete-keychain "$keychain" >/dev/null 2>&1 || true; rm -rf "$tmp"; }
trap cleanup EXIT
printf '%s' "$P12_BASE64" | base64 -D > "$tmp/cert.p12"
printf '%s' "$PROFILE_BASE64" | base64 -D > "$tmp/profile.mobileprovision"
security cms -D -i "$tmp/profile.mobileprovision" > "$tmp/profile.plist"
python3 - "$tmp" <<'PY'
import plistlib,sys,datetime,pathlib
p=pathlib.Path(sys.argv[1]); d=plistlib.loads((p/'profile.plist').read_bytes()); e=d['Entitlements']; assert d['ExpirationDate']>datetime.datetime.utcnow(), 'Expired profile'; assert e['application-identifier']=='ZLYC2CX95C.app.peach1025.ursamajor9745', 'Wrong application identifier'; assert d.get('ProvisionedDevices'), 'No authorized devices'; (p/'entitlements.plist').write_bytes(plistlib.dumps(e)); import hashlib; (p/'fingerprints').write_text('\n'.join(hashlib.sha1(c).hexdigest().upper() for c in d['DeveloperCertificates']))
PY
pw=$(openssl rand -hex 24)
security create-keychain -p "$pw" "$keychain"
security unlock-keychain -p "$pw" "$keychain"
security import "$tmp/cert.p12" -k "$keychain" -P "$P12_PASSWORD" -T /usr/bin/codesign
security set-key-partition-list -S apple-tool:,apple: -s -k "$pw" "$keychain" >/dev/null
identity=$(security find-identity -v -p codesigning "$keychain" | awk '{print $2}' | grep -Fxf "$tmp/fingerprints" | head -1)
: "${identity:?Certificate does not match profile or is not valid}"
app=Payload/App.app
cp "$tmp/profile.mobileprovision" "$app/embedded.mobileprovision"
while IFS= read -r -d '' item; do codesign --force --sign "$identity" --keychain "$keychain" --timestamp=none "$item"; done < <(find "$app" -depth \( -name '*.framework' -o -name '*.dylib' \) -print0)
codesign --force --sign "$identity" --keychain "$keychain" --timestamp=none --entitlements "$tmp/entitlements.plist" "$app"
codesign --verify --deep --strict "$app"
zip -qry output/HuiBrawl-2.3.1-alpha-signed.ipa Payload
