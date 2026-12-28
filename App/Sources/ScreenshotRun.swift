import AppKit
import BlinkengraphsCore
import MacMetrics
import Releases
import SwiftUI

/// `Blinkengraphs --screenshots <scenarios dir> <out dir>`: renders the menu bar Meters, the
/// Panel's tabs for every scenario in dark and light, then Settings and the app icon once; writes PNGs and an index.md, and exits. CI runs it on every push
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
        let files = ((try? FileManager.default.contentsOfDirectory(at: scenarios, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        var index = "| Scenario | Menu bar | Overview | System | Network | Rules |\n|---|---|---|---|---|---|\n"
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
            let dashboard = Dashboard(
                fixture, processes: processes(fixture), name: "en0", kind: "Wi-Fi", addresses: ["192.168.1.24", "2001:db8::24"])
            var cells: [String] = []
            for appearance in [Appearance.dark, .light] {
                let name = "meters-\(fixture.name)\(appearance == .light ? "-light" : "").png"
                meters(dashboard: dashboard, appearance: appearance, to: out.appendingPathComponent(name))
                if appearance == .dark { cells.append("![\(fixture.caption), menu bar](\(name))") }
            }
            for tab in [PanelTab.overview, .system, .network] {
                for appearance in [Appearance.dark, .light] {
                    let name = "panel-\(fixture.name)-\(tab.rawValue.lowercased())\(appearance == .light ? "-light" : "").png"
                    render(dashboard: dashboard, tab: tab, appearance: appearance, to: out.appendingPathComponent(name))
                    if appearance == .dark { cells.append("![\(fixture.caption), \(tab.rawValue)](\(name))") }
                }
            }
            let rules = "panel-\(fixture.name)-rules.png"
            render(dashboard: dashboard, tab: .network, appearance: .dark, walkOpen: true, to: out.appendingPathComponent(rules))
            cells.append("![\(fixture.caption), Network with the rules open](\(rules))")
            index += "| \(fixture.caption) | " + cells.joined(separator: " | ") + " |\n"
            // CI has no pointer, so the hover readout is shown at a fixed spot on every graph.
            for tab in [PanelTab.system, .network] {
                let name = "hover-\(fixture.name)-\(tab.rawValue.lowercased()).png"
                render(dashboard: dashboard, tab: tab, appearance: .dark, hover: 0.7, to: out.appendingPathComponent(name))
                hovers.append("![\(fixture.caption), \(tab.rawValue), hovered](\(name))")
            }
            let hops = "hover-\(fixture.name)-hops.png"
            render(dashboard: dashboard, tab: .network, appearance: .dark, hopHover: 0.5, to: out.appendingPathComponent(hops))
            hovers.append("![\(fixture.caption), Hop Trace, hovered](\(hops))")
        }
        index += "\n| Hovered: System | Network | Hop Trace |\n|---|---|---|\n"
        for row in stride(from: 0, to: hovers.count, by: 3) {
            index += "| " + hovers[row..<min(row + 3, hovers.count)].joined(separator: " | ") + " |\n"
        }
        // Settings and the app icon read no scenario, so each renders once.
        var dashboard = Monitor().dashboard
        var cells: [String] = []
        for appearance in [Appearance.dark, .light] {
            let name = "panel-settings\(appearance == .light ? "-light" : "").png"
            // On a tall screen the scrolling Panel is as tall as its tab, no taller.
            render(
                dashboard: dashboard, tab: .settings, appearance: appearance, maxHeight: 2000,
                to: out.appendingPathComponent(name))
            cells.append("![Settings, \(appearance == .light ? "light" : "dark")](\(name))")
        }
        // A newer release: folded and unfolded on the Overview, then in Settings while a check runs.
        if let file = files.first(where: { $0.lastPathComponent.contains("idle") }),
            let data = try? Data(contentsOf: file), let idle = try? JSONDecoder().decode(Fixture.self, from: data)
        {
            dashboard = Dashboard(
                idle, processes: processes(idle), name: "en0", kind: "Wi-Fi", addresses: ["192.168.1.24", "2001:db8::24"])
        }
        let updates = Updates(offline: true, offer: offer)
        let checking = Updates(offline: true, offer: offer, status: .checking)
        render(
            dashboard: dashboard, tab: .overview, appearance: .dark, updates: updates,
            to: out.appendingPathComponent("panel-update-overview.png"))
        render(
            dashboard: dashboard, tab: .overview, appearance: .dark, notesOpen: true, updates: updates,
            to: out.appendingPathComponent("panel-update-changes.png"))
        render(
            dashboard: dashboard, tab: .settings, appearance: .dark, updates: updates,
            to: out.appendingPathComponent("panel-update-settings.png"))
        render(
            dashboard: dashboard, tab: .settings, appearance: .dark, updates: checking,
            to: out.appendingPathComponent("panel-update-checking.png"))
        // The Theme that turns on every part of the Style, over a path with each severity in it.
        if let file = files.first(where: { $0.lastPathComponent.contains("isp-loss") }),
            let data = try? Data(contentsOf: file), let loss = try? JSONDecoder().decode(Fixture.self, from: data)
        {
            let hacker = Dashboard(
                loss, processes: processes(loss), name: "en0", kind: "Wi-Fi", addresses: ["192.168.1.24", "2001:db8::24"])
            let chosen = UserDefaults.standard.string(forKey: AppSettings.Key.themeDark)
            UserDefaults.standard.set("hacker", forKey: AppSettings.Key.themeDark)
            for tab in [PanelTab.overview, .network] {
                render(
                    dashboard: hacker, tab: tab, appearance: .dark,
                    to: out.appendingPathComponent("theme-hacker-\(tab.rawValue.lowercased()).png"))
            }
            UserDefaults.standard.set(chosen, forKey: AppSettings.Key.themeDark)
            // On a screen shorter than the tab: the Verdict and footer stay, the tab scrolls.
            render(
                dashboard: hacker, tab: .network, appearance: .light, maxHeight: 600,
                to: out.appendingPathComponent("panel-short-screen.png"))
        }
        icon(to: out.appendingPathComponent("app-icon.png"))
        cells.append("![App icon](app-icon.png)")
        index += "\n| Settings | Settings, light | App icon |\n|---|---|---|\n| " + cells.joined(separator: " | ") + " |\n"
        index += "\n| Update on the Overview | What's New | Settings | Checking |\n|---|---|---|---|\n| "
        index += ["overview", "changes", "settings", "checking"].map { "![Update, \($0)](panel-update-\($0).png)" }
            .joined(separator: " | ")
        index += " |\n"
        index += "\n| Hacker, Overview | Hacker, Network |\n|---|---|\n"
        index += "| ![Hacker, Overview](theme-hacker-overview.png) | ![Hacker, Network](theme-hacker-network.png) |\n"
        index += "\n| On a short screen |\n|---|\n| ![Network, scrolling](panel-short-screen.png) |\n"
        try? index.write(to: out.appendingPathComponent("index.md"), atomically: true, encoding: .utf8)
        exit(0)
    }

    /// A newer release, with the notes of the two since the running one.
    private static let offer = Offer(
        version: "99.1.0", page: URL(string: "https://github.com/reconbot/blinkengraphs-mac/releases")!,
        notes: [
            Notes(
                version: "99.1.0",
                groups: [
                    .init(
                        title: "Features",
                        items: ["A latency graph under each Hop", "The CPU Meter draws one bar per logical CPU"])
                ]),
            Notes(
                version: "99.0.1",
                groups: [.init(title: "Bug Fixes", items: ["A tile whose value shrinks to fit keeps its height"])]),
        ])

    /// Draws at 2×, as a Retina display does. The CI runner's display is 1×, and text drawn for it
    /// is only enlarged by a bigger bitmap.
    private final class RetinaWindow: NSWindow {
        override var backingScaleFactor: CGFloat { 2 }
    }

    /// Hosts the Panel in an offscreen window, so AppKit-backed controls draw as they do on screen.
    private static func render(
        dashboard: Dashboard, tab: PanelTab, appearance: Appearance, hover: Double? = nil, hopHover: Double? = nil,
        walkOpen: Bool = false, notesOpen: Bool = false, maxHeight: Double? = nil,
        updates: Updates = Updates(offline: true), to url: URL
    ) {
        UserDefaults.standard.set(appearance.rawValue, forKey: AppSettings.Key.appearance)
        let host = NSHostingView(
            rootView: Themed {
                PanelView(
                    dashboard: dashboard, updates: updates,
                    // Ranged graphs show the fixture's two minutes.
                    selection: PanelSelection(
                        tab, walkOpen: walkOpen, notesOpen: notesOpen, range: .oneMinute, maxHeight: maxHeight))
            }
            .environment(\.graphHoverPreview, hover)
            .environment(\.hopHoverPreview, hopHover))
        host.appearance = NSAppearance(named: appearance == .dark ? .darkAqua : .aqua)
        let size = host.fittingSize
        let window = RetinaWindow(
            contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = host.appearance
        window.contentView = host
        host.frame = NSRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        // Two passes of the run loop let SwiftUI settle before capture.
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        // Settling can shrink the Panel, so the picture takes its size from the view now.
        let bounds = host.bounds
        let scale = window.backingScaleFactor
        guard
            let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int((bounds.width * scale).rounded(.up)),
                pixelsHigh: Int((bounds.height * scale).rounded(.up)), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return }
        rep.size = bounds.size
        host.cacheDisplay(in: bounds, to: rep)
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
    private static func meters(dashboard: Dashboard, appearance: Appearance, to url: URL) {
        let dark = appearance == .dark
        UserDefaults.standard.set(appearance.rawValue, forKey: AppSettings.Key.appearance)
        let image = StatusBar.meters(
            dashboard.meters, pressure: dashboard.reading?.memory.pressure, cores: dashboard.reading?.detail.cores,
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
