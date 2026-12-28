#!/usr/bin/env bash
# Checks that an app's program is stripped, and that the .dSYM beside it is that program's
# (docs/adr/0022). Usage: check-symbols.sh <app>
set -euo pipefail
program="$1/Contents/MacOS/Blinkengraphs"
uuids() { dwarfdump --uuid "$1" | awk '{ print $2, $3 }' | sort; }
[ "$(uuids "$program")" = "$(uuids "$1.dSYM")" ] || { echo "::error::$1.dSYM is not this app's"; exit 1; }
# Swift's own names start with _$s. A stripped program keeps none that aren't exported.
left=$(nm "$program" 2>/dev/null | grep -c ' t _\$s' || true)
[ "$left" -eq 0 ] || { echo "::error::$left local Swift symbols are still in the app"; exit 1; }
echo "stripped: $(stat -f %z "$program") bytes, symbols in $(basename "$1").dSYM"
