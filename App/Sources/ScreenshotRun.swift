import AppKit
import BlinkengraphsCore
import MacMetrics
import SwiftUI

/// A spec fixture scenario (spec fixtures/scenarios): normalized 0–1 series, one per second.
struct Fixture: Decodable {
    var name: String
    var caption: String
    var intervalS: Double
    var cpu: [Double], memory: [Double], disk: [Double], down: [Double], up: [Double]
    /// Null is a lost round.
    var rtt: [Double?]

    enum CodingKeys: String, CodingKey {
        case name, caption, cpu, memory, disk, down, up, rtt
        case intervalS = "interval_s"
    }
}

/// `Blinkengraphs --screenshots <scenarios dir> <out dir>`: renders the menu bar Meters, the
/// Panel's tabs and the Network window for every scenario in dark and light, then Settings and
/// the app icon once; writes PNGs and an index.md, and exits. CI runs it on every push
/// (docs/adr/0010), as Windows and iOS render theirs.
@MainActor
enum ScreenshotRun {
    static var requested: (scenarios: URL, out: URL)? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--screenshots"), i + 2 < args.count else { return nil }
        return (URL(fileURLWithPath: args[i + 1]), URL(fileURLWithPath: args[i + 2]))
    }

    static func run(scenarios: URL, out: URL) {
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        // Ranged graphs show the fixture's two minutes.
        UserDefaults.standard.set(GraphRange.oneMinute.rawValue, forKey: AppSettings.Key.range)
        UserDefaults.standard.set(GraphRange.oneMinute.rawValue, forKey: AppSettings.Key.networkRange)
        let files = ((try? FileManager.default.contentsOfDirectory(at: scenarios, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        var index =
            "| Scenario | Menu bar | Overview | System | Network | Network window | Rules |\n|---|---|---|---|---|---|---|\n"
        var hovers: [String] = []
        for file in files {
            // A scenario that doesn't decode fails the run, rather than leaving a row out unseen.
            let fixture: Fixture
            do {
                fixture = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: file))
            } catch {
                FileHandle.standardError.write(Data("\(file.lastPathComponent): \(error)\n".utf8))
                exit(1)
            }
            let monitor = Monitor()
            monitor.show(
                fixture, processes: processes(fixture), name: "en0", kind: "Wi-Fi", addresses: ["192.168.1.24", "2001:db8::24"])
            var cells: [String] = []
            for appearance in [Appearance.dark, .light] {
                let name = "meters-\(fixture.name)\(appearance == .light ? "-light" : "").png"
                meters(monitor: monitor, appearance: appearance, to: out.appendingPathComponent(name))
                if appearance == .dark { cells.append("![\(fixture.caption), menu bar](\(name))") }
            }
            for tab in [PanelTab.overview, .system, .network] {
                for appearance in [Appearance.dark, .light] {
                    let name = "panel-\(fixture.name)-\(tab.rawValue.lowercased())\(appearance == .light ? "-light" : "").png"
                    render(monitor: monitor, tab: tab, appearance: appearance, to: out.appendingPathComponent(name))
                    if appearance == .dark { cells.append("![\(fixture.caption), \(tab.rawValue)](\(name))") }
                }
            }
            for appearance in [Appearance.dark, .light] {
                let name = "network-window-\(fixture.name)\(appearance == .light ? "-light" : "").png"
                render(
                    Themed { NetworkWindow.Screen(monitor: monitor) }, size: NSSize(width: 560, height: 1900),
                    appearance: appearance, to: out.appendingPathComponent(name))
                if appearance == .dark { cells.append("![\(fixture.caption), Network window](\(name))") }
            }
            let rules = "panel-\(fixture.name)-rules.png"
            render(monitor: monitor, tab: .network, appearance: .dark, walkOpen: true, to: out.appendingPathComponent(rules))
            cells.append("![\(fixture.caption), Network with the rules open](\(rules))")
            index += "| \(fixture.caption) | " + cells.joined(separator: " | ") + " |\n"
            // CI has no pointer, so the hover readout is shown at a fixed spot on every graph.
            for tab in [PanelTab.system, .network] {
                let name = "hover-\(fixture.name)-\(tab.rawValue.lowercased()).png"
                render(monitor: monitor, tab: tab, appearance: .dark, hover: 0.7, to: out.appendingPathComponent(name))
                hovers.append("![\(fixture.caption), \(tab.rawValue), hovered](\(name))")
            }
            let name = "hover-\(fixture.name)-network-window.png"
            render(
                Themed { NetworkWindow.Screen(monitor: monitor) }.environment(\.graphHoverPreview, 0.7),
                size: NSSize(width: 560, height: 1900), appearance: .dark, to: out.appendingPathComponent(name))
            hovers.append("![\(fixture.caption), Network window, hovered](\(name))")
            let hops = "hover-\(fixture.name)-hops.png"
            render(
                Themed { NetworkWindow.Screen(monitor: monitor) }.environment(\.hopHoverPreview, 0.5),
                size: NSSize(width: 560, height: 1900), appearance: .dark, to: out.appendingPathComponent(hops))
            hovers.append("![\(fixture.caption), Hop Trace, hovered](\(hops))")
        }
        index += "\n| Hovered: System | Network | Network window | Hop Trace |\n|---|---|---|---|\n"
        for row in stride(from: 0, to: hovers.count, by: 4) {
            index += "| " + hovers[row..<min(row + 4, hovers.count)].joined(separator: " | ") + " |\n"
        }
        // Settings and the app icon read no scenario, so each renders once.
        let monitor = Monitor()
        var cells: [String] = []
        for appearance in [Appearance.dark, .light] {
            let name = "panel-settings\(appearance == .light ? "-light" : "").png"
            render(monitor: monitor, tab: .settings, appearance: appearance, to: out.appendingPathComponent(name))
            cells.append("![Settings, \(appearance == .light ? "light" : "dark")](\(name))")
        }
        icon(to: out.appendingPathComponent("app-icon.png"))
        cells.append("![App icon](app-icon.png)")
        index += "\n| Settings | Settings, light | App icon |\n|---|---|---|\n| " + cells.joined(separator: " | ") + " |\n"
        try? index.write(to: out.appendingPathComponent("index.md"), atomically: true, encoding: .utf8)
        exit(0)
    }

    /// Hosts the Panel in an offscreen window, so AppKit-backed controls draw as they do on screen.
    private static func render(
        monitor: Monitor, tab: PanelTab, appearance: Appearance, hover: Double? = nil, walkOpen: Bool = false, to url: URL
    ) {
        render(
            Themed {
                PanelView(
                    monitor: monitor, updates: Updates(offline: true), selection: PanelSelection(tab, walkOpen: walkOpen))
            }
            .environment(\.graphHoverPreview, hover),
            size: nil, appearance: appearance, to: url)
    }

    /// `size` nil fits the view; the Network window scrolls, so it takes a tall fixed one.
    private static func render(_ root: some View, size fixed: NSSize?, appearance: Appearance, to url: URL) {
        UserDefaults.standard.set(appearance.rawValue, forKey: AppSettings.Key.appearance)
        let host = NSHostingView(rootView: root)
        host.appearance = NSAppearance(named: appearance == .dark ? .darkAqua : .aqua)
        let size = fixed ?? host.fittingSize
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = host.appearance
        window.contentView = host
        host.frame = NSRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        // Two passes of the run loop let SwiftUI settle before capture.
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    /// The icon Finder and the Dock show, at 256 pt.
    private static func icon(to url: URL) {
        let side = 256
        guard
            let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSApp.applicationIconImage.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    /// The Meters on a strip of menu bar, at 4× so the 2 pt columns stay sharp.
    private static func meters(monitor: Monitor, appearance: Appearance, to url: URL) {
        let dark = appearance == .dark
        UserDefaults.standard.set(appearance.rawValue, forKey: AppSettings.Key.appearance)
        let image = StatusBar.meters(
            monitor.history, pressure: monitor.reading?.memory.pressure, cores: monitor.reading?.detail.cores,
            palette: ThemeStore.shared.palette(dark: dark))
        let pad = 8.0
        let bar = 24.0
        let scale = 4.0
        let size = NSSize(width: image.size.width + pad * 2, height: bar)
        guard
            let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                bytesPerRow: 0, bitsPerPixel: 0)
        else { return }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        // The menu bar's own colours, as macOS 26 draws it over a plain wallpaper.
        (dark ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.92, alpha: 1)).setFill()
        NSRect(origin: .zero, size: size).fill()
        image.draw(in: NSRect(x: pad, y: (bar - image.size.height) / 2, width: image.size.width, height: image.size.height))
        NSGraphicsContext.restoreGraphicsState()
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    /// Processes that fit the scenario's load, since a fixture holds none.
    private static func processes(_ f: Fixture) -> [ProcessRow] {
        let cpu = (f.cpu.last ?? 0) * 100
        return [
            ProcessRow(pid: 501, name: "swift-frontend", cpu: cpu * 0.7, memoryBytes: 1_900_000_000, diskBps: 2_400_000),
            ProcessRow(pid: 502, name: "Safari", cpu: 4, memoryBytes: 1_200_000_000, diskBps: 40_000),
            ProcessRow(pid: 503, name: "WindowServer", cpu: 3, memoryBytes: 420_000_000, diskBps: 0),
            ProcessRow(pid: 504, name: "Mail", cpu: 0.5, memoryBytes: 310_000_000, diskBps: 12_000),
            ProcessRow(pid: 505, name: "Dropbox", cpu: 1, memoryBytes: 280_000_000, diskBps: (f.disk.last ?? 0) * 30_000_000),
        ]
    }
}
