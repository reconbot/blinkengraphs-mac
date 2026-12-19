import BlinkengraphsCore
import MacMetrics
import SwiftUI

/// The Panel: the Verdict, then each Section's current value and recent history.
struct PanelView: View {
    let monitor: Monitor
    @Bindable var updates: Updates
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let tokens = Tokens.forScheme(scheme)
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(monitor.findings.enumerated()), id: \.offset) { _, finding in
                    Label(
                        finding.headline,
                        systemImage: finding.severity == .ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                    )
                    .foregroundStyle(tokens.ui(finding.severity.token))
                    .font(.headline)
                }
            }
            Divider()
            ForEach(Monitor.Section.allCases) { section in
                HStack {
                    Text(section.rawValue).frame(width: 64, alignment: .leading)
                    Sparkline(values: monitor.history[section, default: []], color: tokens.ui(section.token))
                        .frame(height: 24)
                    Text(readout(section)).monospacedDigit().frame(width: 110, alignment: .trailing)
                }
            }
            if !monitor.episodes.list.isEmpty {
                Divider()
                RecentEvents(episodes: monitor.episodes.newest(5), tokens: tokens)
            }
            Divider()
            if let version = updates.available {
                // Offered, never installed unasked (docs/adr/0005).
                HStack {
                    Label("blinkengraphs \(version) is available", systemImage: "arrow.down.circle.fill")
                    Spacer()
                    Button("Update and Relaunch…") { updates.check() }.buttonStyle(.borderedProminent)
                }
                .font(.callout)
                Divider()
            }
            HStack {
                Text(monitor.followedAdapter.map { "Following \($0)" } ?? "No network").foregroundStyle(.secondary)
                Spacer()
                Menu {
                    Text("blinkengraphs \(AppVersion.display)")
                    if updates.managed {
                        Text("Updates are turned off by your organization's policy")
                    } else if !updates.enabled {
                        Text("This build doesn't update itself")
                    } else {
                        Button("Check for Updates…") { updates.check() }.disabled(!updates.canCheck)
                        Toggle("Check for Updates Automatically", isOn: $updates.automaticallyChecks)
                        Toggle("Include Prereleases", isOn: $updates.includePrereleases)
                    }
                    Divider()
                    Button("Quit blinkengraphs") { NSApplication.shared.terminate(nil) }
                } label: {
                    Image(systemName: "gearshape")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }
            .font(.caption)
        }
        .padding(14)
        .frame(width: 380)
    }

    private func readout(_ section: Monitor.Section) -> String {
        guard let r = monitor.reading else { return "–" }
        switch section {
        case .cpu: return r.cpu.busy.map { "\(Int($0.rounded()))%" } ?? "–"
        case .memory:
            let used = r.memoryUsed.map { "\(Int(($0 * 100).rounded()))%" } ?? "–"
            return r.memory.pressure.map { "\(used) · \($0.rawValue)" } ?? used
        case .disk:
            guard let worst = (r.disk.disks ?? []).max(by: { $0.busy < $1.busy }) else { return "–" }
            return "\(Int(worst.busy.rounded()))% · \(Int(worst.responseMs.rounded())) ms"
        case .network:
            return "↓\(rate(r.net.down)) ↑\(rate(r.net.up))"
        }
    }

    private func rate(_ bps: Double?) -> String {
        guard let b = bps else { return "–" }
        return Int64(b).formatted(.byteCount(style: .decimal)) + "/s"
    }
}

private struct Sparkline: View {
    let values: [Double]
    let color: Color

    var body: some View {
        GeometryReader { geo in
            let step = geo.size.width / Double(Monitor.historyLength - 1)
            Path { p in
                for (i, v) in values.enumerated() {
                    let pt = CGPoint(
                        x: geo.size.width - Double(values.count - 1 - i) * step,
                        y: geo.size.height * (1 - min(max(v, 0), 1)))
                    if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                }
            }
            .stroke(color, lineWidth: 1.5)
        }
        .background(color.opacity(0.1), in: .rect(cornerRadius: 3))
    }
}

/// The spec's Episodes, newest first, as Windows shows them on its Overview (spec rules/episodes.md).
private struct RecentEvents: View {
    let episodes: [Episode]
    let tokens: Tokens

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Recent events").font(.caption).foregroundStyle(.secondary)
            ForEach(Array(episodes.enumerated()), id: \.offset) { _, e in
                HStack(alignment: .firstTextBaseline) {
                    Circle().fill(tokens.ui(e.severity.token)).frame(width: 7, height: 7)
                    Text(e.headline).lineLimit(1)
                    Spacer()
                    Text(e.open ? "since \(time(e.start))" : "\(time(e.start))–\(time(e.end))")
                        .monospacedDigit().foregroundStyle(.secondary)
                }
                .font(.caption)
            }
        }
    }

    private func time(_ unix: Int) -> String {
        Date(timeIntervalSince1970: Double(unix)).formatted(date: .omitted, time: .shortened)
    }
}
