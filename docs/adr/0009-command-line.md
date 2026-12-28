# The command line ships inside the app and talks to it over a Unix socket

**Status:** superseded by [ADR 0021](0021-the-command-line-is-the-shared-rust-one.md). Where it ships and how Settings installs it are unchanged; the socket and the commands that used it are gone.

The owner asked for the `blinkengraphs` command line on the Mac, as on Windows ([win ADR 0024](https://github.com/reconbot/blinkengraphs-win/blob/main/docs/adr/0024-command-line-and-tray.md)).

- **Where:** `Blinkengraphs.app/Contents/Helpers/blinkengraphs`. `Contents/MacOS/blinkengraphs` would be the app's own `Blinkengraphs` on a case-insensitive volume. Settings › Install Command Line Tool… links it, and `blinken`, into `/usr/local/bin` through macOS's administrator prompt; Homebrew's prefix on Apple silicon isn't on every PATH, and `/usr/local/bin` is. One app, one zip, one update: Sparkle replaces both together.
- **The socket:** `~/Library/Application Support/blinkengraphs/control.sock`, mode 0600 in a 0700 folder. Each side checks with `getpeereid` that the other is the same user, as Tailscale's safesocket does. One JSON request line, one JSON reply line. Every reply names the protocol, the release and the PID.
- **Versions:** as on Windows, a command that reads or changes what the app does runs only against the same release; `version`, `quit` and `restart` work with any.
- **What needs the app:** `status`, `watch`, `quit` and `update`. `export` and `series` read History's files themselves, read-only, so they work with no app running. `get` and `set` use the app's defaults domain (ADR 0007), which the running app observes.
- **Output:** `status --json` is the spec's Verdict record with `sections`, `connection`, `paused` and `version` beside it (win ADR 0043). `export` writes the spec's Export Rows (`rules/records.md`) in CSV or JSON Lines.
- **`update`:** `update --check` reads the appcast and compares build numbers, honoring Include Prereleases; plain `update` asks the app to show Sparkle's update window. Sparkle has no unattended install for an app it doesn't run inside.

- **`probe` and `linkcheck`** send on their own through the kit's `BlinkengraphsNet` runners and need no app. `probe` covers Windows' live graph, hop tables, `--count` report, `--plain` and piped Result records (win ADR 0040, 0043); it has no keys, scroll-back or `--log` yet. `linkcheck` is the Mac's version of Windows' field report: interfaces, routes and pinned echoes, without Windows' Tailscale and resume sections.
