import AppKit
import BlinkengraphsCore
import SwiftUI

/// One menu-bar item holding every Section's Meter side by side; a click opens the Panel, and a
/// right-click or Control-click opens the same menu as Windows' tray icon.
@MainActor
final class StatusBar: NSObject {
    private static let columns = 11, columnWidth = 2.0, height = 16.0, gap = 4.0

    private let monitor: Monitor
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let selection = PanelSelection()
    /// Sees clicks in other apps while the Panel is open.
    private var outsideClicks: Any?

    init(monitor: Monitor, updates: Updates) {
        self.monitor = monitor
        super.init()
        popover.behavior = .transient
        popover.delegate = self
        // Before the first layout, so the first opening isn't sized to the whole tab.
        fitScreen()
        let hosting = NSHostingController(
            rootView: Themed { LivePanel(monitor: monitor, updates: updates, selection: selection) })
        // The popover follows the tab's height as it changes.
        hosting.sizingOptions = [.preferredContentSize]
        popover.contentViewController = hosting
        item.button?.target = self
        item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        item.button?.setAccessibilityLabel("blinkengraphs")
        redraw()
        observe()
    }

    @objc private func clicked() {
        guard let event = NSApp.currentEvent else { return toggle() }
        if event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            showMenu()
        } else {
            toggle()
        }
    }

    private func toggle() {
        if popover.isShown { popover.performClose(nil) } else { open() }
    }

    private func open() {
        guard let button = item.button else { return }
        selection.range = PanelSelection.defaultRange
        fitScreen()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    fileprivate func closePanel() { popover.performClose(nil) }

    /// The arrow and a margin come off the space between the menu bar and the Dock.
    private func fitScreen() {
        let screen = item.button?.window?.screen ?? NSScreen.main
        selection.maxHeight = max((screen?.visibleFrame.height ?? 800) - 30, 300)
    }

    /// Windows' tray menu: Open, Settings, then Quit (win app/src/win.rs).
    private func showMenu() {
        guard let button = item.button else { return }
        popover.performClose(nil)
        let menu = NSMenu()
        for (title, action) in [
            ("Open blinkengraphs", #selector(openOverview)), ("Settings…", #selector(openSettings)),
        ] {
            menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit blinkengraphs", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY + 4), in: button)
    }

    @objc private func openOverview() {
        selection.tab = .overview
        open()
    }

    @objc private func openSettings() {
        selection.tab = .settings
        open()
    }

    private func observe() {
        withObservationTracking {
            _ = monitor.meters
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.redraw()
                self?.observe()
            }
        }
    }

    private func redraw() {
        let dashboard = monitor.dashboard
        let dark = item.button?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        item.button?.image = Self.meters(
            dashboard.meters, pressure: dashboard.reading?.memory.pressure,
            cores: dashboard.reading?.detail.cores,
            palette: ThemeStore.shared.palette(dark: dark))
        item.button?.toolTip = dashboard.findings.first?.headline
    }

    /// Every Section's Meter side by side, as the menu bar shows them; CI screenshots draw the same.
    /// With `cores` (each logical CPU's busy %), the CPU Meter draws a bar per core instead of history.
    static func meters(
        _ meters: Meters, pressure: ProbeDetails.Pressure?, cores: [Double]? = nil,
        palette: Palette
    ) -> NSImage {
        let sections = Dashboard.Section.allCases
        let meterWidth = Double(Self.columns) * Self.columnWidth
        let size = NSSize(width: Double(sections.count) * meterWidth + Double(sections.count - 1) * Self.gap, height: Self.height)
        return NSImage(size: size, flipped: false) { _ in
            for (i, section) in sections.enumerated() {
                let x0 = Double(i) * (meterWidth + Self.gap)
                palette.tokens.ns(section.token).withAlphaComponent(0.18).setFill()
                NSRect(x: x0, y: 0, width: meterWidth, height: Self.height).fill()
                if section == .cpu, let cores, !cores.isEmpty {
                    let bars = Self.coreBars(cores, columns: Int(meterWidth))
                    let slot = meterWidth / Double(bars.count)
                    for (j, value) in bars.enumerated() {
                        palette.tokens.ns(Self.token(section, value, pressure: pressure, palette: palette)).setFill()
                        let w = slot >= 1.5 ? slot - 0.5 : slot
                        NSRect(x: x0 + Double(j) * slot, y: 0, width: w, height: max(1, value * Self.height)).fill()
                    }
                    continue
                }
                // Newest at the right edge.
                for (j, value) in meters[section].suffix(Self.columns).reversed().enumerated() {
                    let lost = value == Meters.lost
                    palette.tokens.ns(lost ? "color.loss" : Self.token(section, value, pressure: pressure, palette: palette))
                        .setFill()
                    let h = max(1, min(value, 1) * Self.height)
                    NSRect(x: x0 + meterWidth - Double(j + 1) * Self.columnWidth, y: 0, width: Self.columnWidth, height: h).fill()
                }
            }
            return true
        }
    }
}

extension StatusBar {
    /// Each core's share of 1, at most `columns` bars: past that, a bar shows the busiest of the
    /// cores it covers, so one pinned core never averages away.
    static func coreBars(_ cores: [Double], columns: Int) -> [Double] {
        let n = cores.count
        let cols = min(n, max(columns, 1))
        return (0..<cols).map { c in
            let lo = c * n / cols
            let hi = max(lo + 1, (c + 1) * n / cols)
            return min(max((cores[lo..<hi].max() ?? 0) / 100, 0), 1)
        }
    }

    /// A column's color: warn, then crit, past the Meter thresholds, as Windows' Meters do; the
    /// Network Meter stays in its own color, since a full link isn't a fault.
    static func token(_ section: Dashboard.Section, _ value: Double, pressure: ProbeDetails.Pressure?, palette: Palette)
        -> String
    {
        switch section {
        case .network: section.token
        case .memory: palette.memoryToken(pressure, share: value)
        default: palette.levelToken(section.name, value)
        }
    }
}

extension StatusBar: NSPopoverDelegate {
    func popoverWillShow(_ notification: Notification) {
        monitor.panelOpen = true
        // `.transient` closes on a click elsewhere only while this app is active, and a menu bar app
        // often isn't. Global monitors for the mouse need no permission.
        guard outsideClicks == nil else { return }
        outsideClicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) {
            [weak self] _ in
            MainActor.assumeIsolated {
                // Add Theme's file dialog can run in another process; a click there isn't leaving.
                guard NSApp.modalWindow == nil else { return }
                self?.closePanel()
            }
        }
    }

    func popoverDidClose(_ notification: Notification) {
        monitor.panelOpen = false
        if let outsideClicks { NSEvent.removeMonitor(outsideClicks) }
        outsideClicks = nil
    }
}
