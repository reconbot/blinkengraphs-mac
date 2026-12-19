# History is the kit's: local series on disk, Pauses for sleep and switching away

**Status:** accepted

Windows keeps a year of History and draws ranges from 1m to All ([win ADR 0017](https://github.com/reconbot/blinkengraphs-win/blob/main/docs/adr/0017-history-follows-the-spec.md), [0018](https://github.com/reconbot/blinkengraphs-win/blob/main/docs/adr/0018-history-is-raw-plus-archives.md)). The Mac uses the kit's `Measurements` and `HistoryStore` ([kit ADR 0005](https://github.com/reconbot/blinkengraphs-kit/blob/main/docs/adr/0005-history-store-and-local-series.md)), the same files as iOS, so the Probes that come next record beside the local series with no new store.

- **Where:** `~/Library/Application Support/blinkengraphs/history`. The kit's default, `Application Support/history`, assumes a sandbox container; an unsandboxed app (ADR 0002) would put it in the folder every app shares.
- **Series:** `cpu://` busy, `memory://` commit and page_ins, `disk://all` busy and response_ms of the busiest disk, `net://auto` down and up, under the kit's `Link.local`, so a network change doesn't split them.
- **`commit` holds memory in use** (app, wired and compressed pages ÷ physical, in %). macOS has no commit charge (spec `docs/local-metrics.md`), and this is what the Memory Meter shows. No rule reads `commit` on macOS: the Local memory rule reads pressure. Records name it `commit`; a reader comparing it with Windows' commit % should know it's the nearest Mac value, not the same quantity.
- **Saving:** every 5 s by the kit's `ProbeEngine` (ADR 0011), at each Pause, and at quit (`applicationShouldTerminate` waits for it). A kill loses at most 5 s, and the kit's restore turns the gap into a Pause.
- **Pauses** (win ADR 0019): system sleep, display sleep and fast user switching pause measuring; waking resumes it after the spec's Wake Delay, other returns at once. A launch within 5 minutes of boot counts as a wake, since login items start then.
- **Episodes** are saved beside Raw as `episodes.json` and restored at launch.
