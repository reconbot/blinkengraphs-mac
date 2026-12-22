# 12. The Network View is its own window

Superseded by [ADR 0014](0014-the-panel-is-the-only-window.md): the window is gone.

The owner wanted the iOS app's network tool on the desktop, in a window to sit in while diagnosing, not the Panel's popover, which closes when it loses focus. Spec 13.3.0 names it the Network View (`rules/network-view.md`); Windows has it too (win ADR 0047).

- **Opened from the Panel's Network tab**, as a normal resizable window that stays until closed. It reads the same `monitor.engine` as the Panel, so the two never disagree.
- **The iOS screen, ported.** `App/Sources/NetworkWindow/` holds the iOS app's Dashboard, graphs and sections, nested in `NetworkWindow` so they don't collide with the Panel's own `Card`, `LatencyCard` and `Sparkline`. Two copies of one screen will drift; once both settle, they belong in a kit SwiftUI product both apps import.
- **What differs from iOS:** no SIMs or cellular opt-in; the Link is named from its interface (`en0` Wi-Fi, other `en` Ethernet, `utun` VPN); macOS gives a desktop path no Low Data or link-quality rating, so those chips don't show; the report says macOS and its version. Report and copy use the kit's `Report` and `Redactor`, as iOS does.
