# The command line is the shared Rust one

**Status:** accepted. Supersedes [ADR 0009](0009-command-line.md).

[Spec ADR 0019](https://github.com/reconbot/blinkengraphs/blob/main/docs/adr/0019-the-command-line-stands-alone.md) makes the command line one Rust utility for Windows, macOS and Linux that never talks to an app. The Swift one is gone, and `CLI/` is a small Cargo package that calls [blinkengraphs-rs](https://github.com/reconbot/blinkengraphs-rs)'s `cli::run`, at the commit it pins.

- **It still ships in the app**, at `Contents/Helpers/blinken`, and Settings › Install Command Line Tool… still links it into `/usr/local/bin`. It is signed and notarized with the app (ADR 0020), and Sparkle updates both.
- **It is called `blinken`** ([spec ADR 0023](https://github.com/reconbot/blinkengraphs/blob/main/docs/adr/0023-the-command-is-blinken.md)). Versions before 3.0 linked both `blinkengraphs` and `blinken` to `Contents/Helpers/blinkengraphs`, so the app keeps a link there, or an update would break both. Installing the command line again removes the old `/usr/local/bin/blinkengraphs`.
- **Each release also has it alone**, in `blinkengraphs-cli-<version>-mac.tar.gz`, taken out of the signed app, because this repo holds the Apple signing.
- **Xcode builds it**, in a build phase that runs `scripts/build-cli.sh`, so building the app needs Rust. `BUILD_CLI=NO` leaves it out, as the screenshots do.
- **The app's socket is gone**, and with it `status`, `watch`, `start`, `restart`, `quit`, `get`, `set`, `update`, `export`, `series` and `linkcheck`. The menu, the Panel and `defaults` do what is left of them.
- **Settings › Export All… writes History**, every Row as the spec's Export Rows, since no command does any more.

## Considered options

- **Copy a released command line into the app.** It needs no Rust here, but a release of the app would wait for one of the command line, and its signature would have to be replaced anyway.
- **Download it apart from the app.** Two things to install and update.
