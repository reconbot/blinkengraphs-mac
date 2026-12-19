#!/usr/bin/env bash
# Creates the EdDSA key that signs updates (docs/adr/0005): the private seed goes to the repo
# secret SPARKLE_ED_KEY, and the public key, printed last, goes in Config/Base.xcconfig.
# Needs openssl and an authenticated gh. Keep the .der file safe or delete it: without the
# seed, installed copies take no further updates and need one manual reinstall.
set -euo pipefail
der=${1:-sparkle-ed25519.der}
[[ -e "$der" ]] && { echo "$der exists; refusing to overwrite a key" >&2; exit 1; }
openssl genpkey -algorithm ed25519 -outform DER -out "$der"
# PKCS#8 and SPKI DER both end with the raw 32-byte key, Sparkle's format.
tail -c 32 "$der" | base64 | gh secret set SPARKLE_ED_KEY -R reconbot/blinkengraphs-mac
echo "SPARKLE_PUBLIC_KEY = $(openssl pkey -inform DER -in "$der" -pubout -outform DER | tail -c 32 | base64)"
