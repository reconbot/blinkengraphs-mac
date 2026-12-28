# CI renders the Panel from the spec's fixtures, as Windows and iOS do

**Status:** accepted

The owner asked for screenshots in CI like Windows' ([win ADR 0004](https://github.com/reconbot/blinkengraphs-win/blob/main/docs/adr/0004-ci-screenshots-from-headless-rendering.md)) and iOS's. `Blinkengraphs --screenshots <scenarios> <out>` loads each of the spec's `fixtures/scenarios`, turns its series into a `Dashboard` (ADR 0018) with Meters, History and a Reading, judges the Verdict on the last values, and renders the menu bar Meters, Overview, System and Network, in dark and light, to PNG with an `index.md`. Settings and the app icon read no scenario, so they render once. Then it exits.

- **Offscreen window, not `ImageRenderer`:** `ImageRenderer` draws AppKit-backed controls, such as segmented pickers and menus, as placeholders. An `NSHostingView` in a borderless window, captured with `cacheDisplay`, draws them as on screen. The `macos-26` runner has a window server.
- **Fixtures hold no processes**, so the run invents five that fit the scenario's load. The Verdict is the rules' own, unsettled, since a fixture has no clock to settle on.
- A pull request renders with the `screenshots` label ([ADR 0016](0016-each-ci-run-earns-its-minutes.md)).
- **Pictures stay out of a clone.** A clone downloads every branch, and one `ci-screenshots` branch that kept every render had grown to 369 MB beside 0.4 MB of code.
  - **A pull request's** go to `screenshots-pr-<number>`, one commit that each render replaces, and a comment shows them. `clean-screenshots.yml` deletes the branch a day after the pull request closes, merged or not, and the comment's pictures break.
  - **`main`'s** are a workflow artifact, kept 30 days.
  - **A release** carries them all in `blinkengraphs-<version>-screenshots.zip`, from its nearest rendered ancestor. Its notes show none.
  - **The README's** are the files in `docs/screenshots/`. `readme-screenshots.yml` puts `main`'s newest on the release pull request, so they change with each release. The spec's README shows some of them too.
