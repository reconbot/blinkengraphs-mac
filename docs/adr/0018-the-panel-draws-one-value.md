# The Panel, the Meters and `status` draw one Dashboard value

`Monitor` was both the live sampler and the screenshot fixture. Six of its members asked "am I a fixture?" before answering, and a view that read around them, as the hop table did with `monitor.engine.hopNames`, showed the live app inside a fixture's screenshot.

`Dashboard` now holds everything shown. `Monitor.dashboard` makes it from the engine and the counters; `Dashboard(fixture, …)` makes it from a scenario. The views, the menu bar Meters and `status --json` take the value and can't reach the Monitor. iOS has had the same shape since its first release (its `Dashboard.swift`).

- A new field is a `Dashboard` property with no default, or one a fixture can leave empty on purpose, so the compiler asks both makers for it.
- `LivePanel` is the only view that knows the Monitor. It draws again when anything the value reads changes, about once a second, and only it observes.
- `Monitor.meters` stays observable apart from the value: the menu bar item redraws on it alone.
- `Dashboard.swift` and `FixtureDashboard.swift` import no AppKit, SwiftUI or Network, so they compile on Linux beside the kit's `BlinkengraphsCore`.
