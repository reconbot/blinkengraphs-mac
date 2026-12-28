# Releases are signed with Developer ID and notarized

**Status:** accepted; replaces the ad-hoc signature of [ADR 0002](0002-ad-hoc-signed-outside-the-app-store.md) for releases and prereleases

The owner asked for code signing. A notarized app opens without the trip to System Settings, and its signature names a team instead of one exact build, so macOS can keep its Local Network answer across updates ([Apple TN3179](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy)). The app still ships outside the App Store, unsandboxed.

- **A job of its own signs.** `sign-app` in `release.yml` sits between the build and the Sparkle signature. The build runs the repo's code and its packages, so it holds no secrets. The secrets are in the GitHub environment `publish`, which only `main` can read.
- **Named and guarded as on iOS** ([ios ADR 0027](https://github.com/reconbot/blinkengraphs-ios/blob/main/docs/adr/0027-testflight-from-ci.md)): the same environment, `ASC_` secrets and `APPLE_TEAM_ID` switch, one Apple team, and scripts with no dependencies. The bundle ID stays `io.github.reconbot.blinkengraphs`; Developer ID needs no App ID registered.
- **Prereleases too**, so an update never swaps a notarized copy for an ad-hoc one.
- **Off until set up.** Without the repository variable `APPLE_TEAM_ID` the job is skipped and the ad-hoc build ships, as before. With it, a failure to sign or notarize publishes nothing.
- **The hardened runtime comes with the signature**, not from `project.yml`: with an ad-hoc signature it refuses to load `Sparkle.framework`, which would break local builds. The app needs no entitlements.
- **The Sparkle key stays** ([ADR 0005](0005-releases-and-self-update.md)). Sparkle accepts a move from ad-hoc to Developer ID when the update carries a valid EdDSA signature ([SUUpdateValidator](https://github.com/sparkle-project/Sparkle/blob/2.11.0/Sparkle/SUUpdateValidator.m)).

## Considered options

- **Apple's cloud signing, as iOS uses.** No certificate to store or renew, but an API key can't cloud sign with Developer ID: [Apple calls it a known bug](https://developer.apple.com/forums/thread/776036).
- **A `.p12` file as the secret.** Needs a password and a Mac to make one that macOS can read back. The certificate and its key are stored as they are, and the job packs them.
- **The iOS repo's API key.** It's an Admin key, for cloud signing. Notarizing needs less, so the Mac gets a key of its own.

## Consequences

- Certificates from Apple's current authority last [one year](https://developer.apple.com/help/account/certificates/replace-developer-id-certificates/). The job warns 45 days ahead; `docs/signing.md` has the renewal. Copies already signed keep working.
- Every push that publishes waits for Apple's notary service, usually minutes, and uses a second macOS runner.
- A stolen certificate key lets someone sign as this team until Apple revokes it, and revoking stops every copy signed with it from opening.
