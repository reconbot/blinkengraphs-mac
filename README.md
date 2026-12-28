<p align="center"><img src="https://raw.githubusercontent.com/reconbot/blinkengraphs/main/brand/icon.svg" width="96" height="96" alt="blinkengraphs icon: three bars in blue, green and light blue"></p>

<h1 align="center">blinkengraphs for Mac</h1>

<p align="center"><strong>Is it this Mac, your Wi-Fi, or your internet provider?</strong></p>

<p align="center"><a href="https://github.com/reconbot/blinkengraphs-mac/releases/latest"><b>Download</b></a> · <a href="#install">Install</a> · <a href="#using-it">Using it</a> · <a href="#command-line">Command line</a> · <a href="https://github.com/reconbot/blinkengraphs#download">Windows, iPhone and Apple TV</a></p>

blinkengraphs puts live CPU, memory, disk, network and latency graphs in the menu bar. When something feels slow, click them: it says in plain words where the trouble is.

<p align="center">
  <img src="https://raw.githubusercontent.com/reconbot/blinkengraphs-mac/ci-screenshots/main/meters-isp-loss.png" width="284" alt="Menu bar graphs: CPU, memory, disk, network, and latency in orange and red">
</p>

<p align="center">
  <img align="top" src="https://raw.githubusercontent.com/reconbot/blinkengraphs-mac/ci-screenshots/main/panel-isp-loss-overview.png" width="380" alt="The Panel during a provider fault: Your provider is losing 23% of packets">
  &nbsp;
  <img align="top" src="https://raw.githubusercontent.com/reconbot/blinkengraphs-mac/ci-screenshots/main/panel-cpu-pinned-system.png" width="380" alt="The System tab with the CPU pinned at 96%, a bar per core and the busiest processes">
</p>

<p align="center"><sub>Left: a fault at the internet provider. Right: an overloaded Mac.</sub></p>

- **An answer, not just numbers.** The Verdict compares checks of your router and the internet to tell local trouble from your provider's.
- **Always visible.** One small graph each for CPU, memory, disk, network and latency.
- **The culprit.** The processes using the most CPU, memory and disk.
- **History.** Scroll back from one minute to a year.
- **Private.** No account and no telemetry.

Inspired by [iStat Menus](https://bjango.com/mac/istatmenus/), [MenuMeters](https://github.com/yujitach/MenuMeters), [gping](https://github.com/orf/gping) and [mtr](https://www.bitwizard.nl/mtr/).

## Install

Needs macOS 26 or later, on Apple silicon or Intel.

1. Download `blinkengraphs-<version>-mac.zip` from the [latest release](https://github.com/reconbot/blinkengraphs-mac/releases/latest), under **Assets**.
2. Unzip it and move **Blinkengraphs** to Applications.
3. Open it. macOS blocks it the first time, because the app isn't notarized by Apple yet ([ADR 0002](docs/adr/0002-ad-hoc-signed-outside-the-app-store.md)). Go to **System Settings › Privacy & Security**, scroll down and click **Open Anyway** ([Apple's instructions](https://support.apple.com/en-us/102445)).
4. The graphs appear in the menu bar. To keep them there, turn on **Settings › Start at login** in the Panel.

**Updating:** a newer release shows on the Overview with what's new in it, and Update installs it. Version 1.10.0 and earlier can't install it: there, Download opens its page, and you replace the old app with the new one, once ([ADR 0005](docs/adr/0005-releases-and-self-update.md)).

<details><summary>From a terminal</summary>

`xattr -dr com.apple.quarantine /Applications/Blinkengraphs.app` allows the app without System Settings. `gh attestation verify blinkengraphs-<version>-mac.zip -R reconbot/blinkengraphs-mac` checks that this repository's release workflow built it.

</details>

## Using it

- Click the graphs to open the Panel. Click the Verdict to see each check it made, in order.
- Right-click or Control-click them for Open, Settings and Quit. Quit is also at the bottom right of the Panel, or ⌘Q while it's open.
- **System** shows CPU per core, memory, disk and processes. **Network** shows latency by ping, HTTPS and DNS, a trace of each hop, and your public address.
- **Settings** has the Light and Dark Themes, and can add your own.

<p align="center">
  <img align="top" src="https://raw.githubusercontent.com/reconbot/blinkengraphs-mac/ci-screenshots/main/panel-isp-loss-network.png" width="320" alt="The Network tab: latency, throughput, and a graph for each router on the way, showing where loss begins">
  &nbsp;
  <img align="top" src="https://raw.githubusercontent.com/reconbot/blinkengraphs-mac/ci-screenshots/main/panel-idle-overview-light.png" width="380" alt="The Overview in light mode: All clear">
</p>

If macOS asks to let blinkengraphs find devices on your local network, allow it: that is how it checks your router. Blocked checks show as denied, never as loss.

## Command line

**Settings › Install Command Line Tool…** puts `blinkengraphs`, and the short `blinken`, in `/usr/local/bin` ([ADR 0009](docs/adr/0009-command-line.md)). Start with `blinkengraphs status`, or `blinkengraphs probe example.com` for a live graph in the terminal.

<details><summary>Every command</summary>

| Command | Does |
|---|---|
| `blinkengraphs` | its version and help |
| `blinkengraphs start` | start the app, unless it is already running |
| `blinkengraphs restart` | quit the running app, whatever its version, and start this one |
| `blinkengraphs status` | the Verdict, each Section's reading, each Probe's latency and the Public Address; `--json` for scripts, as the spec's Verdict record with the rest beside it |
| `blinkengraphs watch` | `status` every second until Ctrl+C; `--every S`, `--json` (one object per line) |
| `blinkengraphs probe [URL ...]` | a live round-trip graph per Probe, as gping draws, above the hops of each `trace://`, as mtr lists them, with reverse DNS names. A Probe is a spec URL: `icmp://host`, `tcp://host:port`, `dns://host`, `http(s)://…` or `trace://host`; a bare host or `gateway` is ICMP; `?via=Wi-Fi` or `?via=Ethernet` sends it out that adapter. `--count N` stops after N rounds with a report, `--every S` paces them, `--plain` prints a line per round. Piped, or with `--json`, stdout gets each round's spec Result record. Needs no app |
| `blinkengraphs linkcheck` | a Markdown report of the interfaces, the route each Diagnostics host takes, and an echo to each pinned to each interface; `--raw` keeps addresses unmasked |
| `blinkengraphs export [PATH]` | stored History as the spec's Export Rows, CSV or JSON Lines (`--format csv\|jsonl`), filtered by `--since`/`--until` (`24h`, `7d` or a UTC date), `--series GLOB` and `--resolution 5m\|1h\|1d`; `-` writes to stdout |
| `blinkengraphs series` | each stored series with its resolutions, first and last time and row count; `--json` |
| `blinkengraphs get [KEY]` | settings, or the ones named; `--json` |
| `blinkengraphs set --KEY=VALUE` | change settings, such as `--theme.dark=dracula`; `--reset=KEY` restores a default |
| `blinkengraphs update` | ask the app to check for a newer release; `--check` only reports it |
| `blinkengraphs version` | its version and the running app's |
| `blinkengraphs quit` | save and close the app |

</details>

## Repositories

| Repo | Contents |
|---|---|
| [blinkengraphs](https://github.com/reconbot/blinkengraphs) | Start here: what it is, downloads, and the shared spec |
| [blinkengraphs-win](https://github.com/reconbot/blinkengraphs-win) | Windows 11 app and command line (Rust) |
| [blinkengraphs-linux](https://github.com/reconbot/blinkengraphs-linux) | Linux command line (Rust) |
| [blinkengraphs-mac](https://github.com/reconbot/blinkengraphs-mac) | macOS menu bar app and command line (Swift) |
| [blinkengraphs-ios](https://github.com/reconbot/blinkengraphs-ios) | iPhone, iPad and Apple TV app (Swift) |
| [blinkengraphs-android](https://github.com/reconbot/blinkengraphs-android) | Android app (Kotlin) |
| [blinkengraphs-kit](https://github.com/reconbot/blinkengraphs-kit) | Swift package the Apple apps share |
| [blinkengraphs-rs](https://github.com/reconbot/blinkengraphs-rs) | Rust crates the Windows and Linux programs share |

## For developers

```sh
git submodule update --init
brew install xcodegen && xcodegen generate
open Blinkengraphs.xcodeproj
swift test --package-path MacMetrics    # counter-to-Metric math
swift test --package-path Releases      # which release to offer, and its change log
swift format lint --strict -r App CLI Shared MacMetrics Releases
scripts/kit-vectors.sh                  # the shared core against this app's spec pin
```

Built with Swift, SwiftUI and AppKit, and distributed outside the Mac App Store because the App Sandbox blocks the per-process view. The vocabulary, Verdict rules, test vectors and design tokens come from the [spec](https://github.com/reconbot/blinkengraphs); the rules code is [blinkengraphs-kit](https://github.com/reconbot/blinkengraphs-kit), shared with iOS, and CI runs the spec's vectors against it. Decisions are in [`docs/adr/`](docs/adr/).

Every push to `main` publishes a prerelease and renders these screenshots from demo data ([ADR 0010](docs/adr/0010-ci-screenshots.md)).

## License

[MIT](LICENSE)
