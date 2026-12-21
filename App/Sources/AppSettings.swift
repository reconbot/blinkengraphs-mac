import BlinkengraphsCore
import Foundation

/// The user's settings, in the app's defaults domain under dotted keys, so the command line can
/// read and write the same ones (`defaults read io.github.reconbot.blinkengraphs`).
enum AppSettings {
    enum Key {
        static let appearance = "appearance"
        static let themeLight = "theme.light"
        static let themeDark = "theme.dark"
        static let processSort = "panel.processSort"
        static let range = "panel.range"
        /// Whether the CPU Meter draws the cpu Probe's `cores` series (spec `rules/probe.md`).
        static let meterCores = "meter.cpu.cores"
    }

    /// On unless turned off: local Probes put every series on their Meter by default.
    static var meterCores: Bool { UserDefaults.standard.object(forKey: Key.meterCores) as? Bool ?? true }

    static var appearance: Appearance {
        UserDefaults.standard.string(forKey: Key.appearance).flatMap(Appearance.init(rawValue:))
            ?? SpecResources.defaults.appearance
    }

    static var themes: Defaults.ThemeChoice {
        let d = SpecResources.defaults.theme
        return .init(
            light: UserDefaults.standard.string(forKey: Key.themeLight) ?? d.light,
            dark: UserDefaults.standard.string(forKey: Key.themeDark) ?? d.dark)
    }
}

extension Appearance {
    var label: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}
