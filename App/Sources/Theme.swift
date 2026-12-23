import AppKit
import BlinkengraphsCore
import Observation
import SwiftUI

extension RGB {
    var nsColor: NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1) }
    var color: Color { Color(nsColor) }
}

extension Tokens {
    /// The token, or gray when the pinned spec lacks it, so a renamed token shows instead of crashing.
    func ns(_ path: String) -> NSColor { color(path)?.nsColor ?? .systemGray }
    func ui(_ path: String) -> Color { Color(ns(path)) }
}

extension Severity {
    var token: String {
        switch self {
        case .crit: "color.severity.crit"
        case .warn: "color.severity.warn"
        case .ok: "color.severity.ok"
        }
    }
}

/// The colors and Style drawn now: the Light Theme's in the light Appearance, the Dark Theme's in
/// the dark one (spec tokens/README.md, "Themes").
struct Palette: Sendable {
    var tokens: Tokens
    var style: Theme.Style

    func color(_ path: String) -> Color { tokens.ui(path) }
    func severity(_ s: Severity) -> Color { color(s.token) }
    /// A Finding's color. Paused and Checking judge nothing, so they never take the green of All
    /// clear (spec rules/verdict-state.md); nor does a missing Verdict.
    func finding(_ f: Finding?) -> Color { f.map { $0.judges ? severity($0.severity) : textWeak } ?? textWeak }
    func section(_ name: String) -> Color { color("color.section.\(name)") }
    /// The Section colour a Probe's line takes by its ProbeLayout slot, so it keeps its colour
    /// when others change; the same order as iOS.
    static func seriesSection(_ slot: Int) -> String {
        let order = ["latency", "network", "upload", "memory", "disk", "cpu"]
        return order[slot % order.count]
    }

    var background: Color { color("color.surface.background") }
    var card: Color { color("color.surface.card") }
    var cardEdge: Color { color("color.surface.card-edge") }
    var text: Color { color("color.surface.text") }
    var textWeak: Color { color("color.surface.text-weak") }
    var accent: Color { color("color.surface.accent") }
    var accentText: Color { color("color.surface.accent-text") }

    /// A Meter's fill past these shares of full scale reads warn, then crit.
    var meterWarn: Double { tokens.number("threshold.meter-warn") ?? 0.6 }
    var meterCrit: Double { tokens.number("threshold.meter-crit") ?? 0.85 }

    /// The level color of a 0–1 reading: the Section's own until warn.
    func level(_ section: String, _ share: Double) -> Color { color(levelToken(section, share)) }

    func levelToken(_ section: String, _ share: Double) -> String {
        share >= meterCrit ? Severity.crit.token : share >= meterWarn ? Severity.warn.token : "color.section.\(section)"
    }

    /// Memory's color is the OS's Memory Pressure level, the judgment System's card names beside
    /// it, not a share of RAM (spec CONTEXT.md, "Memory Pressure"); without one, the share's level.
    func memoryToken(_ pressure: ProbeDetails.Pressure?, share: Double) -> String {
        switch pressure {
        case .critical: Severity.crit.token
        case .warn: Severity.warn.token
        case .normal: "color.section.memory"
        case nil: levelToken("memory", share)
        }
    }

    func dash(_ section: String) -> [CGFloat] {
        switch style.stroke(section) {
        case .solid: []
        case .dashed: [6, 4]
        case .dotted: [1, 4]
        }
    }
}

extension EnvironmentValues {
    @Entry var palette = Palette(tokens: SpecResources.theme.colors(.dark), style: SpecResources.theme.style)
}

/// The Themes on offer: blinkengraphs, the spec's shipped ones, and the user's own files in
/// Application Support/blinkengraphs/themes.
@MainActor @Observable
final class ThemeStore {
    static let shared = ThemeStore()

    private(set) var catalog: ThemeCatalog
    /// The user's own Themes, by id.
    private(set) var added: [String] = []

    private static var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("blinkengraphs/themes", isDirectory: true)
    }

    private init() {
        catalog = ThemeCatalog(base: SpecResources.theme, shipped: SpecResources.shippedThemes)
        reload()
    }

    private func reload() {
        var catalog = ThemeCatalog(base: SpecResources.theme, shipped: SpecResources.shippedThemes)
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.directory, includingPropertiesForKeys: nil)) ?? []
        var added: [String] = []
        for url in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            if let data = try? Data(contentsOf: url), let theme = try? catalog.add(data) { added.append(theme.id) }
        }
        self.catalog = catalog
        self.added = added
    }

    /// Adds a Theme file; one the spec's rules refuse throws `Theme.Refusal`.
    @discardableResult
    func add(_ file: Data) throws -> Theme {
        let theme = try catalog.add(file)
        // The id names the file, so it must be a plain file name.
        guard theme.id.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }) else {
            reload()
            throw Theme.Refusal.format
        }
        try FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
        try file.write(to: Self.directory.appendingPathComponent("\(theme.id).tokens.json"), options: .atomic)
        reload()
        return theme
    }

    /// A setting still naming the removed Theme draws blinkengraphs.
    func remove(_ id: String) {
        try? FileManager.default.removeItem(at: Self.directory.appendingPathComponent("\(id).tokens.json"))
        reload()
    }

    /// What to draw for the saved choices and whether the system shows dark.
    func palette(dark systemDark: Bool) -> Palette {
        let drawn = catalog.drawn(AppSettings.themes, appearance: AppSettings.appearance, systemDark: systemDark)
        return Palette(tokens: drawn.theme.colors(drawn.set), style: drawn.theme.style)
    }
}

/// Draws its content in the chosen Themes: the root of every window and popover.
struct Themed<Content: View>: View {
    @AppStorage(AppSettings.Key.themeLight) private var light = SpecResources.defaults.theme.light
    @AppStorage(AppSettings.Key.themeDark) private var dark = SpecResources.defaults.theme.dark
    @AppStorage(AppSettings.Key.appearance) private var appearance = SpecResources.defaults.appearance
    @Environment(\.colorScheme) private var scheme
    private let content: Content

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        let drawn = ThemeStore.shared.catalog.drawn(
            .init(light: light, dark: dark), appearance: appearance, systemDark: scheme == .dark)
        content
            .environment(\.palette, Palette(tokens: drawn.theme.colors(drawn.set), style: drawn.theme.style))
            .environment(\.colorScheme, drawn.set == .dark ? .dark : .light)
            .fontDesign(drawn.theme.style.monospace ? .monospaced : nil)
    }
}

/// A Theme at a glance: its background, accent and four Section colors.
struct Swatches: View {
    let palette: Palette

    var body: some View {
        HStack(spacing: 2) {
            ForEach(["cpu", "memory", "network", "latency"], id: \.self) { s in
                Circle().fill(palette.section(s)).frame(width: 8, height: 8)
            }
        }
        .padding(3)
        .background(palette.background, in: .capsule)
        .overlay(Capsule().strokeBorder(palette.accent, lineWidth: 1))
    }
}

extension Finding {
    /// Whether it says something about the network or this Mac, as Paused and Checking don't.
    var judges: Bool { domain != .paused && domain != .checking }

    var symbol: String {
        switch domain {
        case .paused: "pause.circle.fill"
        case .checking: "ellipsis.circle.fill"
        default: severity == .ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
        }
    }
}
