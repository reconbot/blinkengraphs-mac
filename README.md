# blinkengraphs for macOS

Menu-bar CPU, memory, disk, network and latency graphs for macOS, with a plain-language Verdict on why the Mac is slow or the network isn't responding.

**Status:** early. The menu bar shows CPU, memory, disk, network and latency Meters. The Panel gives the Verdict on local load and the network, with latency Probes, Hop Traces, the Public Address and the busiest processes. Needs macOS 26 or later. The [Windows](https://github.com/reconbot/blinkengraphs-win) and [iOS](https://github.com/reconbot/blinkengraphs-ios) versions ship today.

<p align="center">
  <img src="https://raw.githubusercontent.com/reconbot/blinkengraphs-mac/ci-screenshots/main/panel-cpu-pinned-overview.png" width="300" alt="The Panel's Overview while the CPU is pinned">
  &nbsp;
  <img src="https://raw.githubusercontent.com/reconbot/blinkengraphs-mac/ci-screenshots/main/panel-cpu-pinned-system.png" width="300" alt="The Panel's System tab with per-core CPU and the busiest processes">
</p>

Click the Meters to open the Panel; right-click or Control-click them for Open, Network Window, Settings and Quit. Quit is also at the bottom right of the Panel, or ⌘Q while it's open.

Screenshots are rendered by CI from the spec's fixture data on every push to `main` ([ADR 0010](docs/adr/0010-ci-screenshots.md)).

## Install

Download `blinkengraphs-<version>-mac.zip` from [Releases](https://github.com/reconbot/blinkengraphs-mac/releases): one app for Apple silicon and Intel. It is ad-hoc signed, not notarized ([ADR 0002](docs/adr/0002-ad-hoc-signed-outside-the-app-store.md)). Unzip it into Applications, then allow it once: System Settings › Privacy & Security › Open Anyway, or `xattr -dr com.apple.quarantine /Applications/Blinkengraphs.app`.

`gh attestation verify blinkengraphs-<version>-mac.zip -R reconbot/blinkengraphs-mac` checks it was built by this repo's release workflow.

## Updates

The app checks for updates daily and offers one in the Panel; nothing installs until you click Update and Relaunch. The gear menu has Check for Updates…, the daily check, and Include Prereleases: every push to `main` publishes a prerelease, and the five newest are kept. Updates are verified with an EdDSA key ([ADR 0005](docs/adr/0005-releases-and-self-update.md)). 1.0 shipped before that key existed, so it can't update itself: install the next release by hand once, and updates work from there. An administrator can turn them off with a configuration profile ([ADR 0006](docs/adr/0006-managed-updates.md)).

## Command line

Settings › Install Command Line Tool… puts `blinkengraphs`, and the short `blinken`, in `/usr/local/bin` ([ADR 0009](docs/adr/0009-command-line.md)).

| Command | Does |
|---|---|
| `blinkengraphs` | its version and help |
| `blinkengraphs start` | start the app, unless it is already running |
| `blinkengraphs restart` | quit the running app, whatever its version, and start this one |
| `blinkengraphs status` | the Verdict, each Section's reading, each Probe's latency and the Public Address; `--json` for scripts, as the spec's Verdict record with the rest beside it |
| `blinkengraphs watch` | `status` every second until Ctrl+C; `--every S`, `--json` (one object per line) |
| `blinkengraphs probe [URL ...]` | a live round-trip graph per Probe, as gping draws, above the hops of each `trace://`, as mtr lists them, with reverse DNS names. A Probe is a spec URL: `icmp://host`, `tcp://host:port`, `dns://host`, `http(s)://…` or `trace://host`; a bare host or `gateway` is ICMP. `--count N` stops after N rounds with a report, `--every S` paces them, `--plain` prints a line per round. Piped, or with `--json`, stdout gets each round's spec Result record. Needs no app |
| `blinkengraphs linkcheck` | a Markdown report of the interfaces, the route each Diagnostics host takes, and an echo to each pinned to each interface; `--raw` keeps addresses unmasked |
| `blinkengraphs export [PATH]` | stored History as the spec's Export Rows, CSV or JSON Lines (`--format csv\|jsonl`), filtered by `--since`/`--until` (`24h`, `7d` or a UTC date), `--series GLOB` and `--resolution 5m\|1h\|1d`; `-` writes to stdout |
| `blinkengraphs series` | each stored series with its resolutions, first and last time and row count; `--json` |
| `blinkengraphs get [KEY]` | settings, or the ones named; `--json` |
| `blinkengraphs set --KEY=VALUE` | change settings, such as `--theme.dark=dracula`; `--reset=KEY` restores a default |
| `blinkengraphs update` | ask the app to check for a newer release; `--check` only reports it |
| `blinkengraphs version` | its version and the running app's |
| `blinkengraphs quit` | save and close the app |

## Build

```sh
git submodule update --init
brew install xcodegen && xcodegen generate
open Blinkengraphs.xcodeproj
swift test --package-path MacMetrics    # counter-to-Metric math
swift format lint --strict -r App CLI Shared MacMetrics
scripts/kit-vectors.sh                  # the shared core against this app's spec pin
```

## Scope

- Meters in the menu bar (`NSStatusItem`): CPU (a bar per core, or busy over time), memory pressure, network, disk, latency.
- A Panel with history graphs, latency probes, the hop trace and the top processes.
- Built natively with Swift, SwiftUI and AppKit.
- Distributed outside the Mac App Store, because the App Sandbox blocks the per-process view.

## Spec

The vocabulary, Verdict rules, test vectors and design tokens live in [reconbot/blinkengraphs](https://github.com/reconbot/blinkengraphs). The rules code is shared with iOS through [blinkengraphs-kit](https://github.com/reconbot/blinkengraphs-kit), and this app's CI runs the spec's vectors against it.

## Repositories

| Repo | Contents |
|---|---|
| [blinkengraphs](https://github.com/reconbot/blinkengraphs) | Landing page and shared spec |
| [blinkengraphs-win](https://github.com/reconbot/blinkengraphs-win) | Windows 11 app (Rust) |
| [blinkengraphs-mac](https://github.com/reconbot/blinkengraphs-mac) | macOS menu bar app |
| [blinkengraphs-ios](https://github.com/reconbot/blinkengraphs-ios) | iOS network diagnosis app |
| [blinkengraphs-kit](https://github.com/reconbot/blinkengraphs-kit) | Swift package shared by the iOS and macOS apps |
