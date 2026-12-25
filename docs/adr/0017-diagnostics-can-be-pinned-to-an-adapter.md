# Diagnostics can be pinned to an adapter

**Status:** accepted

Every Probe and Hop Trace followed the default route, with no way to trace the Wi-Fi path while Ethernet carries traffic. Windows has an Adapter setting for this. The spec's `via` is the rule (`rules/probe-group.md`, "Diagnostics").

- **Settings › Diagnostics › Adapter** is Follow default route, Wi-Fi or Ethernet, stored as `diagnostics.via`, so `blinkengraphs set --diagnostics.via=Wi-Fi` changes it too. It moves every Diagnostics member at once, because the Verdict judges one Link. The Mac app has no Probe Groups, so there is no picker per Probe.
- **A pinned adapter that isn't connected makes the Verdict Offline,** "Ethernet not connected". Nothing falls back to the default route.
- **An adapter is its kind,** not `en0` ([kit ADR 0010](https://github.com/reconbot/blinkengraphs-kit/blob/main/docs/adr/0010-via-names-a-kind-of-interface.md)). With two wired adapters, Ethernet is the one macOS prefers.
- **`blinkengraphs probe` takes `?via=Wi-Fi` on each URL,** so two adapters can be traced side by side.
