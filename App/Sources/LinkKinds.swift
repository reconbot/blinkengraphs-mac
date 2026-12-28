import BlinkengraphsCore
import BlinkengraphsNet

extension LinkWatcher {
    /// What a Mac's Probes can be set to (spec rules/probe.md, "Parameters").
    static let kinds: [LinkKind] = [.wifi, .wired]
}
