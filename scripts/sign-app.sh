#!/usr/bin/env bash
# Signs an app with Developer ID for notarization (docs/adr/0020), inside out: every nested
# program first, since a signature seals what it contains.
# Usage: sign-app.sh <app> <certificate .cer> <private key .pem> [team ID to require]
# Runs on macOS's bash 3.2 and LibreSSL.
set -euo pipefail
app=$1 cer=$2 key=$3 team=${4:-}

work=$(mktemp -d)
keychain="$work/signing.keychain-db"
searched=()
while IFS= read -r k; do searched+=("$k"); done < <(security list-keychains -d user | sed 's/^ *"//; s/"$//')
cleanup() {
  security list-keychains -d user -s "${searched[@]}"
  security delete-keychain "$keychain" 2>/dev/null || true
  rm -rf "$work"
}
trap cleanup EXIT

umask 077
password=$(/usr/bin/openssl rand -hex 24)
/usr/bin/openssl x509 -inform DER -in "$cer" -out "$work/cert.pem"
# /usr/bin/openssl is LibreSSL: Security can't read the .p12 a current OpenSSL writes by default.
/usr/bin/openssl pkcs12 -export -inkey "$key" -in "$work/cert.pem" -out "$work/id.p12" -passout "pass:$password"
security create-keychain -p "$password" "$keychain"
security set-keychain-settings -lut 3600 "$keychain"
security unlock-keychain -p "$password" "$keychain"
security import "$work/id.p12" -k "$keychain" -P "$password" -T /usr/bin/codesign >/dev/null
# Without this, codesign waits for a permission dialog nobody can click.
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$password" "$keychain" >/dev/null
# codesign looks for the certificate's chain in the search list.
security list-keychains -d user -s "$keychain" "${searched[@]}"
identity=$(/usr/bin/openssl x509 -in "$work/cert.pem" -noout -fingerprint -sha1 | sed 's/.*=//; s/://g')

sign() { codesign --force --sign "$identity" --keychain "$keychain" --options runtime --timestamp "$@"; }

# Sparkle's order (https://sparkle-project.org/documentation/sandboxing/#code-signing); only its
# Downloader carries entitlements. The app gets none: a plain build's allow a debugger to attach,
# which notarization refuses.
sparkle="$app/Contents/Frameworks/Sparkle.framework"
b="$sparkle/Versions/B"
sign "$b/XPCServices/Installer.xpc"
sign --preserve-metadata=entitlements "$b/XPCServices/Downloader.xpc"
sign "$b/Autoupdate"
sign "$b/Updater.app"
sign "$sparkle"
for helper in "$app"/Contents/Helpers/*; do [ -L "$helper" ] || sign "$helper"; done
sign "$app"

codesign --verify --deep --strict --verbose=2 "$app"
# A program added to the bundle but not signed above would fail notarization minutes later.
count=0
while IFS= read -r -d '' file; do
  [[ "$(file -b "$file")" == Mach-O* ]] || continue
  count=$((count + 1))
  info=$(codesign -dvv "$file" 2>&1)
  grep -q 'flags=.*runtime' <<<"$info" || { echo "::error::no hardened runtime: $file"; exit 1; }
  grep -q '^Timestamp=' <<<"$info" || { echo "::error::no secure timestamp: $file"; exit 1; }
  if [ -n "$team" ]; then
    grep -qx "TeamIdentifier=$team" <<<"$info" || { echo "::error::not signed by team $team: $file"; exit 1; }
  fi
done < <(find "$app" -type f -print0)
echo "Signed $count programs in $(basename "$app")"
