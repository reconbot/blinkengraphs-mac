#!/usr/bin/env bash
# Runs blinkengraphs-kit's tests, at the version project.yml pins, against this repo's spec pin,
# so the shared core passes the vectors of the spec this app ships (kit docs/adr/0001).
set -euo pipefail
cd "$(dirname "$0")/.."
pin=$(awk '/BlinkengraphsKit:/ { f = 1 } f && /(exactVersion|revision):/ { print $1 $2; exit }' project.yml)
version=${pin#*:}
case "$pin" in
  exactVersion:*) ref="v$version" ;;
  revision:*) ref="$version" ;;
  *) echo "no BlinkengraphsKit exactVersion or revision in project.yml" >&2; exit 1 ;;
esac
grep -Eq "(exact|revision): \"$version\"" MacMetrics/Package.swift \
  || { echo "MacMetrics/Package.swift does not pin blinkengraphs-kit $version" >&2; exit 1; }
dir=$(mktemp -d)
git init --quiet "$dir"
git -C "$dir" fetch --quiet --depth 1 https://github.com/reconbot/blinkengraphs-kit.git "$ref"
git -C "$dir" checkout --quiet FETCH_HEAD
BLINKENGRAPHS_SPEC="$PWD/spec" swift test --package-path "$dir"
