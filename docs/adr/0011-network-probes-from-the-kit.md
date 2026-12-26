# Network Probes run on the kit's ProbeEngine

**Status:** accepted

The Mac sends the Diagnostics' network Probes (Gateway, ICMP, HTTPS, DNS, the Captive-portal check, Hop Traces and the Public Address) with reconbot/blinkengraphs-kit's `ProbeEngine`, the scheduler the iOS app runs. `Monitor` owns one engine for the life of the app: it feeds the engine the local Probes it samples (`recordLocal`, `setLast`, `setUploadPeak`), reports the default route from an `NWPathMonitor` (`PathWatcher.swift`), and reads the settled Verdict, History and Episodes back from it. `Monitor.dashboard` hands them to the Panel (ADR 0018), so there is one schedule, one History and one Verdict.

The engine replaces the History saving and loading of ADR 0008: it saves every 5 s and loads at its first start. History stays in `~/Library/Application Support/blinkengraphs/history`. A Pause (sleep, display sleep, a switched session) stops the engine; the resume starts it again with `.wake` after sleep or a sign-in launch, and re-applies the last route, since `NWPathMonitor` may not report again.

Local Network Privacy covers Mac apps since macOS 15. The Gateway Probe asks for it (`NSLocalNetworkUsageDescription`); a refused send is `denied`, shown as such and never as loss (kit `ProbeRunner`, `HTTPProbe`).

Probes run on the followed Link alone, the one carrying the default route or the adapter Diagnostics pins (ADR 0017), as on Windows ([win ADR 0034](https://github.com/reconbot/blinkengraphs-win/blob/main/docs/adr/0034-probes-run-on-the-followed-link.md)): `Monitor` reports the other Links to the engine but doesn't let it measure them. This departs from the spec's "each Link is measured on its own" for the same reason, and voids no vector.

`SpecResources.supports` keeps the iOS filter for network Probes (a `via` naming a kind of adapter, no TCP Hop Trace, encodable DNS types) and adds every local scheme.

A fixture scenario for CI screenshots carries no network Probes yet, so the Panel's Latency card shows dashes there.
