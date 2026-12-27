# Releases and self-update follow Windows: a prerelease per push, Sparkle with an EdDSA key

**Status:** accepted; [ADR 0015](0015-the-app-finds-updates-itself.md) replaces how an update is found and offered

The owner asked for a release pipeline comparable to Windows and automatic updates, with code signing left for later ([ADR 0002](0002-ad-hoc-signed-outside-the-app-store.md)). This mirrors [win ADR 0027](https://github.com/reconbot/blinkengraphs-win/blob/main/docs/adr/0027-one-version-everywhere.md) and [win ADR 0028](https://github.com/reconbot/blinkengraphs-win/blob/main/docs/adr/0028-auto-update.md) where macOS allows.

## Versions

- **Releases**: release-please cuts tag `v1.0.0` as a draft; `release.yml` attaches `blinkengraphs-1.0.0-mac.zip`, then publishes.
- **Each other push to `main`** (but see [ADR 0016](0016-each-ci-run-earns-its-minutes.md)) publishes prerelease `v1.0.0-prerelease.123` of the version release-please has pending (else the last release's next patch), plus the workflow run number. The five newest are kept.
- **A tagged release doesn't wait for the last merge's prerelease.** Each has its own concurrency group in `release.yml`, because in the shared one a release waited up to 11 minutes, and a merge cancels a release still waiting. Merges still share a group, so only the newest one waiting builds. Publishing is one at a time, and the appcast never swaps a build for an older one.
- **`CFBundleShortVersionString`** is that version. **`CFBundleVersion`** is the run number: it only grows, so Sparkle, which compares `CFBundleVersion`, ranks a release above every prerelease built before it. A local build says 1.
- Each zip is one universal app (Apple silicon and Intel) with a GitHub build-provenance attestation (`gh attestation verify`).

## Updating

[Sparkle 2](https://sparkle-project.org) is the Mac convention: it downloads, verifies, replaces the bundle, clears quarantine and relaunches. It works with ad-hoc signing given an EdDSA key ([SUUpdateValidator](https://github.com/sparkle-project/Sparkle/blob/2.11.0/Sparkle/SUUpdateValidator.m): "adhoc signing can be used at minimum").

- **The key** is an Ed25519 seed in the repo secret `SPARKLE_ED_KEY`, made by `scripts/update-key.sh`; its public half is `SPARKLE_PUBLIC_KEY` in `Config/Base.xcconfig`, copied into `SUPublicEDKey`. Only the `sign-update` job reads the secret; it runs no checkout and no build, and fails if the built app trusts a different key. OpenSSL signs; its Ed25519 signatures verify under Sparkle's own `ed25519_verify`.
- **The appcast** is `appcast.xml` on the `appcast` branch, served from raw.githubusercontent.com, so publishing needs no Pages setup. It holds one item for the newest release and one on Sparkle's `prerelease` channel for the newest prerelease (`scripts/appcast.py`). Release notes link to the GitHub release.
- **Checking**: daily, while Check for Updates Automatically is on (the default). Include Prereleases adds the `prerelease` channel and checks at once.
- **Offering**: a scheduled find is a line in the Panel with Update and Relaunch, not a window that would open behind the front app (Sparkle's gentle reminders). Nothing installs without that click or Check for Updates.
- A build without the key (local, or before the key exists) doesn't start the updater, and says so in the Panel's menu.

## Considered options

- **A custom updater like Windows, trusting GitHub's SHA-256 digest.** Rejected by the owner: anyone holding the GitHub account could ship an update. Windows pins its Authenticode publisher; the EdDSA key is the Mac's equivalent until Developer ID exists.
- **GitHub Pages for the appcast.** Rejected: it needs a repository setting; the raw branch needs none.
- **The CLI's `update` command.** Waits for the Mac command line.

## Consequences

- Losing the key strands installed copies: they need one manual reinstall of a build with the new key.
- Moving to Developer ID (ADR 0002) keeps the key: Sparkle then checks both.
- `workflow_dispatch` with an old tag rebuilds it with a new, higher build number; publish it only for the newest release.
