import Releases
import SwiftUI

/// A newer release, with its change log (docs/adr/0015): on the Overview, where What's New unfolds
/// the log, and in Settings, where it always shows. Nothing installs without the click.
struct UpdateOffer: View {
    let updates: Updates
    let offer: Offer
    /// Nil where the change log always shows.
    var open: Binding<Bool>?
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("blinkengraphs \(offer.version) is available", systemImage: "arrow.down.circle.fill")
                .fontWeight(.semibold)
            HStack {
                Button(updates.installs ? "Update and Relaunch…" : "Download…") { updates.install() }
                    .buttonStyle(.borderedProminent).tint(palette.accent)
                    .help(
                        updates.installs
                            ? "Download it, check its signature and relaunch"
                            : "This build can't update itself: get the new one from GitHub and replace the app")
                if let open {
                    Button {
                        open.wrappedValue.toggle()
                    } label: {
                        Label("What's New", systemImage: open.wrappedValue ? "chevron.up" : "chevron.down")
                    }
                    .buttonStyle(.bordered)
                }
            }
            if open?.wrappedValue ?? true { changeLog }
        }
        .font(.callout)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.accent.opacity(0.15), in: .rect(cornerRadius: palette.style.cornerRadius))
    }

    /// Every release since the running one, newest first, then the way to the full notes.
    private var changeLog: some View {
        VStack(alignment: .leading, spacing: 4) {
            Divider()
            ForEach(offer.notes, id: \.version) { notes in
                // One release's version is already in the title.
                if offer.notes.count > 1 { Text(notes.version).fontWeight(.semibold) }
                ForEach(Array(notes.groups.enumerated()), id: \.offset) { _, group in
                    Text(group.title).font(.caption).foregroundStyle(palette.textWeak)
                    ForEach(Array(group.items.enumerated()), id: \.offset) { _, item in
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(verbatim: "•")
                            Text(verbatim: item).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                if notes.groups.isEmpty { Text("Maintenance only.").foregroundStyle(palette.textWeak) }
            }
            Button("Release Notes on GitHub") { updates.openPage() }.buttonStyle(.link)
        }
    }
}

/// Where the last check stands, on one line of one height, so checking moves nothing.
struct UpdateStatus: View {
    let updates: Updates
    @Environment(\.palette) private var palette

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            HStack(spacing: 6) {
                if updates.status == .checking { ProgressView().controlSize(.small) }
                Text(text(now: context.date)).lineLimit(1).truncationMode(.tail).foregroundStyle(color).glowingToFit(color)
            }
            .frame(height: 18)
            .help(text(now: context.date))
        }
    }

    private var color: Color {
        if case .failed = updates.status { palette.severity(.warn) } else { palette.textWeak }
    }

    private func text(now: Date) -> String {
        let when = updates.lastChecked.map { "Last checked \(GraphReadout.ago(now.timeIntervalSince($0)))" }
        switch updates.status {
        case .checking: return "Checking for updates…"
        case .failed(let why): return "Couldn't check for updates: \(why)"
        case .newest: return ["You're up to date.", when].compactMap(\.self).joined(separator: " ")
        case .idle: return when ?? "Not checked yet"
        }
    }
}
