"""Notes for a prerelease: release-please's pending changelog, then how to install it.

Usage: prerelease_notes.py <last release tag> <sha> <owner/repo> <notarized: true|false> < pending release PR body
"""

import re
import sys

last, sha, repo, notarized = sys.argv[1:5]
body = sys.stdin.read()

# release-please puts its changelog between the first and last "---" rules.
parts = re.split(r"^---\s*$", body, flags=re.M)
changes = "\n".join(parts[1:-1]).strip() if len(parts) >= 3 else ""
# Its "## [x.y.z](compare link) (date)" heading names a version not yet released.
changes = re.sub(r"^## \[[^\]]*\]\([^)]*\).*\n*", "", changes, count=1).strip()

since = f"[{last}](https://github.com/{repo}/compare/{last}...{sha})" if last else "the first release"
print(f"Prerelease of main at {sha[:7]}: the newest changes, before they are released.\n")
print(f"## Changes since {since}\n")
print(changes or "Nothing user-facing yet: only maintenance since the last release.")
install = (
    "Unzip into Applications and open it. It is signed with Developer ID and notarized by Apple. "
    if notarized == "true"
    else "Unzip into Applications, then allow it once: System Settings › Privacy & Security › Open Anyway. "
    "It is ad-hoc signed, not notarized. "
)
print(
    f"\n## Install\n\n{install}"
    "Copies with Include Prereleases on update themselves; "
    f"`gh attestation verify <file> -R {repo}` checks where it was built."
)
