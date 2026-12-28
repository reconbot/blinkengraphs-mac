#!/usr/bin/env bash
# Sets up Developer ID signing and notarization for releases (docs/signing.md), and renews the
# certificate each year. Needs openssl and a gh signed in as the repository's owner.
#
#   developer-id.sh request [folder]
#       makes a private key and the certificate request to upload to Apple
#   developer-id.sh install <certificate.cer> [<AuthKey_KEYID.p8> <issuer ID>]
#       checks the certificate and stores it, with its key, for the release workflow; the API key
#       is needed the first time only. Run it where `request` left the key, or set KEY=<path>.
set -euo pipefail
repo=reconbot/blinkengraphs-mac
environment=publish

usage() { sed -n '5,11s/^# \{0,1\}//p' "$0" >&2; exit 2; }
die() { echo "$*" >&2; exit 1; }

request() {
  local dir=${1:-.}
  local key="$dir/developer-id.key.pem" csr="$dir/developer-id.certSigningRequest"
  [ -e "$key" ] && die "$key exists; refusing to overwrite a key"
  umask 077
  # Apple takes RSA 2048 for Developer ID.
  openssl genrsa -out "$key" 2048 2>/dev/null
  # Apple replaces the subject with the team's own.
  openssl req -new -key "$key" -out "$csr" -subj "/CN=blinkengraphs Developer ID"
  echo "Upload $csr at https://developer.apple.com/account/resources/certificates/add"
  echo "Choose Developer ID Application, then G2 Sub-CA. Keep $key for the install step."
}

install() {
  [ $# -eq 1 ] || [ $# -eq 3 ] || usage
  local cer=$1 p8=${2:-} issuer=${3:-} key=${KEY:-developer-id.key.pem}
  local file
  for file in "$cer" "$key" ${p8:+"$p8"}; do [ -f "$file" ] || die "no file $file"; done

  local subject authority team
  subject=$(openssl x509 -inform DER -in "$cer" -noout -subject -nameopt multiline)
  grep -q 'commonName *= Developer ID Application: ' <<<"$subject" ||
    die "$cer is not a Developer ID Application certificate"
  authority=$(openssl x509 -inform DER -in "$cer" -noout -issuer -nameopt multiline)
  grep -q 'organizationalUnitName *= G2$' <<<"$authority" ||
    die "$cer comes from the authority that expires on 2027-02-01; create it again and choose G2 Sub-CA"
  [ "$(openssl x509 -inform DER -in "$cer" -noout -pubkey)" = "$(openssl pkey -in "$key" -pubout)" ] ||
    die "$cer was not made from $key"
  team=$(sed -n 's/^ *organizationalUnitName *= //p' <<<"$subject")
  [[ "$team" =~ ^[A-Z0-9]{10}$ ]] || die "no team ID in $cer"

  local key_id=
  if [ -n "$p8" ]; then
    key_id=$(basename "$p8" .p8); key_id=${key_id#AuthKey_}
    [[ "$key_id" =~ ^[A-Z0-9]{10}$ ]] || die "$p8 should keep Apple's name, AuthKey_<key ID>.p8"
    [[ "$issuer" =~ ^[0-9a-f-]{36}$ ]] || die "the issuer ID is the long ID above the keys in App Store Connect"
    openssl pkey -in "$p8" -noout || die "$p8 is not a private key"
  fi

  # Only main can read the environment's secrets, so a pull request can't sign anything.
  if ! gh api "repos/$repo/environments/$environment" >/dev/null 2>&1; then
    gh api -X PUT "repos/$repo/environments/$environment" --input - >/dev/null \
      <<<'{"deployment_branch_policy":{"protected_branches":false,"custom_branch_policies":true}}'
    gh api -X POST "repos/$repo/environments/$environment/deployment-branch-policies" -f name=main >/dev/null
  fi
  openssl base64 -A -in "$cer" | gh secret set DEVELOPER_ID_CERTIFICATE -R "$repo" --env "$environment"
  gh secret set DEVELOPER_ID_KEY -R "$repo" --env "$environment" <"$key"
  if [ -n "$p8" ]; then
    gh secret set ASC_KEY_P8 -R "$repo" --env "$environment" <"$p8"
    gh secret set ASC_KEY_ID -R "$repo" --env "$environment" --body "$key_id"
    gh secret set ASC_ISSUER_ID -R "$repo" --env "$environment" --body "$issuer"
  fi
  # Last, because it turns signing on.
  gh variable set APPLE_TEAM_ID -R "$repo" --body "$team"
  echo "Stored for team $team. The certificate expires $(openssl x509 -inform DER -in "$cer" -noout -enddate | cut -d= -f2)."
  echo "Save $key${p8:+ and $p8} in a password manager, then delete the files here."
}

case "${1:-}" in
  request) shift; request "$@" ;;
  install) shift; install "$@" ;;
  *) usage ;;
esac
