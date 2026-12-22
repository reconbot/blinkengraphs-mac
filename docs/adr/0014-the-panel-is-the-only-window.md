# The Panel is the only window

**Status:** accepted

The Network View's window ([ADR 0012](0012-the-network-view-is-its-own-window.md)) missed the mark for the owner, here and on Windows ([win ADR 0048](https://github.com/reconbot/blinkengraphs-win/blob/main/docs/adr/0048-the-panel-is-the-only-window.md)). The Panel's Network tab had grown the same latency graph, Hop Traces and Public Address, so the window mostly repeated it. The window, the Network tab's button and the menu's Network Window item are removed, with the copy of the iOS screen behind them.

- **Gone with the window:** the copied network report, plain or redacted; a sparkline card per Probe; the Networks list and Compare networks; route-change markers; the IPv4, IPv6, Gateway and VPN chips; the Public Address's AS number and its notes on how DNS and HTTPS disagree; and a network view that stays open, since the Panel closes when it loses focus and has no pin as Windows' does.
- **The spec's Network View** (`rules/network-view.md`) is the iOS app's screen; this app doesn't draw it.
