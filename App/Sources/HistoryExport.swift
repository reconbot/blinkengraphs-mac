import AppKit
import BlinkengraphsCore
import UniformTypeIdentifiers

/// Writes every stored Row as the spec's Export Rows (spec rules/records.md), wherever the person
/// chooses. Reads History's files, beside the app's appends, so a long export blocks nothing.
enum HistoryExport {
    private static let lines = UTType(filenameExtension: "jsonl") ?? .plainText

    /// Asks where, then writes; nil when the person cancels, else what to tell them.
    @MainActor static func run() async -> String? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText, lines]
        panel.showsContentTypes = true
        panel.nameFieldStringValue = "blinkengraphs-history-\(stamp(Date()))"
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        let folder = Monitor.historyDirectory
        let defaults = SpecResources.defaults
        return await Task.detached {
            do {
                let stored = rows(history(in: folder, defaults: defaults))
                try Data(text(stored, csv: url.pathExtension != "jsonl").utf8).write(to: url)
                return "Wrote \(stored.count) rows to \(url.lastPathComponent)."
            } catch {
                return "Couldn't write \(url.lastPathComponent): \(error.localizedDescription)"
            }
        }.value
    }

    static func stamp(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        return f.string(from: date)
    }

    static func text(_ rows: [RowRecord], csv: Bool) -> String {
        var out = csv ? Records.rowHeader : ""
        for r in rows {
            let record = Record.row(r)
            out += csv ? (record.csvLine ?? "") : record.jsonLine
        }
        return out
    }

    private static func history(in folder: URL, defaults: Defaults) -> History {
        var records: [HistoryRecord] = []
        if let data = try? Data(contentsOf: folder.appendingPathComponent("archives.bin")) {
            records += HistoryCodec.decode(data)
        }
        let raw = folder.appendingPathComponent("raw", isDirectory: true)
        let files = (try? FileManager.default.contentsOfDirectory(at: raw, includingPropertiesForKeys: nil)) ?? []
        // Each is named by the second it starts at.
        let start = { (url: URL) in Int(url.deletingPathExtension().lastPathComponent) ?? 0 }
        for url in files.sorted(by: { start($0) < start($1) }) {
            if let data = try? Data(contentsOf: url) { records += HistoryCodec.decode(data) }
        }
        var history = History(defaults: defaults)
        history.replay(records)
        // Steps that ended since the app last wrote count too.
        history.advance(now: Int(Date().timeIntervalSince1970))
        return history
    }

    /// Every Row of every Archive, oldest first within each series.
    private static func rows(_ h: History) -> [RowRecord] {
        var out: [RowRecord] = []
        for (level, archives) in h.archives.enumerated() {
            for (key, archive) in archives.sorted(by: { $0.key.series < $1.key.series }) {
                let network = !(Probe(String(key.series.split(separator: "#").first ?? ""))?.scheme.isLocal ?? false)
                for (start, row) in archive.rows.sorted(by: { $0.key < $1.key }) {
                    out.append(
                        RowRecord(
                            key: key.series, interface: key.link.interface, gateway: key.link.gateway,
                            archive: "A\(level + 1)", start: start, stepS: archive.step, row: row, network: network))
                }
            }
        }
        return out
    }
}
