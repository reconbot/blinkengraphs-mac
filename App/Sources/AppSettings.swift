import BlinkengraphsCore
import BlinkengraphsNet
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
        static let via = "diagnostics.via"
    }

    static var appearance: Appearance {
        UserDefaults.standard.string(forKey: Key.appearance).flatMap(Appearance.init(rawValue:))
            ?? SpecResources.defaults.appearance
    }

    /// The adapter Diagnostics measures: `auto` follows the default route (spec
    /// rules/probe-group.md, `via`). A value this Mac can't take, such as a typo in `set`, is `auto`.
    static var via: String {
        let stored = UserDefaults.standard.string(forKey: Key.via)
        return LinkWatcher.kinds.map(\.rawValue).first { $0 == stored } ?? SpecResources.defaults.diagnostics.via
    }

    static var probeConfig: ProbeConfig {
        var config = SpecResources.defaults.probeConfig
        config.diagnostics.via = via
        return config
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
