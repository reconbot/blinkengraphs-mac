# CI renders the Panel from the spec's fixtures, as Windows and iOS do

**Status:** accepted

The owner asked for screenshots in CI like Windows' ([win ADR 0004](https://github.com/reconbot/blinkengraphs-win/blob/main/docs/adr/0004-ci-screenshots-from-headless-rendering.md)) and iOS's. `Blinkengraphs --screenshots <scenarios> <out>` loads each of the spec's `fixtures/scenarios`, turns its series into a `Dashboard` (ADR 0018) with Meters, History and a Reading, judges the Verdict on the last values, and renders the menu bar Meters, Overview, System and Network, in dark and light, to PNG with an `index.md`. Settings and the app icon read no scenario, so they render once. Then it exits.

- **Offscreen window, not `ImageRenderer`:** `ImageRenderer` draws AppKit-backed controls, such as segmented pickers and menus, as placeholders. An `NSHostingView` in a borderless window, captured with `cacheDisplay`, draws them as on screen. The `macos-26` runner has a window server.
- **Fixtures hold no processes**, so the run invents five that fit the scenario's load. The Verdict is the rules' own, unsettled, since a fixture has no clock to settle on.
- `screenshots.yml` pushes them to the `ci-screenshots` branch, at the commit's SHA and, for `main`, at `main/`, which the README shows. A pull request with the `screenshots` label gets a comment with them ([ADR 0016](0016-each-ci-run-earns-its-minutes.md)).
- After each release and prerelease publishes, `release-screenshots.yml` appends every screenshot of the commit it ships to the release notes, as Windows does. It reads the nearest commit with screenshots, since `screenshots.yml` skips some.
