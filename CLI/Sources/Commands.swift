import BlinkengraphsCore
import Foundation

enum Lifecycle {
    static func start() {
        if let running = CLI.app(sameRelease: false) {
            guard running.version == CLI.version else {
                CLI.fail("the app \(running.version) is running; run `blinkengraphs restart` to start \(CLI.version)")
            }
            print("blinkengraphs \(running.version) is already running")
            return
        }
        guard let app = CLI.appBundle else { CLI.fail("can't find Blinkengraphs.app around this command") }
        let open = Process()
        open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        open.arguments = [app.path]
        do { try open.run() } catch { CLI.fail("couldn't start \(app.path): \(error.localizedDescription)") }
        open.waitUntilExit()
        for _ in 0..<50 where Control.send(.init(command: .hello), timeout: 1) == nil { usleep(200_000) }
        print("started blinkengraphs \(CLI.version)")
    }

    /// `quit` and its Hello never change, so this works with any release (win ADR 0024).
    static func quit(wait: Bool) {
        guard Control.send(.init(command: .quit)) != nil else { return }
        guard wait else { return }
        for _ in 0..<50 where Control.send(.init(command: .hello), timeout: 1) != nil { usleep(200_000) }
    }
}

enum StatusCommand {
    static func run(json: Bool) {
        guard let status = fetch() else { CLI.fail("the app isn't running; run `blinkengraphs start`") }
        print(json ? status : text(status))
    }

    static func watch(every: Double, json: Bool) {
        while true {
            guard let status = fetch() else { CLI.fail("the app isn't running; run `blinkengraphs start`") }
            if json {
                print(status)
            } else {
                // Clear the screen and home the cursor, as `watch` does.
                print("\u{1B}[2J\u{1B}[H" + text(status))
            }
            fflush(stdout)
            usleep(useconds_t(every * 1_000_000))
        }
    }

    private static func fetch() -> String? {
        guard CLI.app() != nil else { return nil }
        return Control.send(.init(command: .status))?.status
    }

    static func text(_ json: String) -> String {
        guard let o = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] else { return json }
        var lines: [String] = []
        let connection = o["connection"] as? [String: Any] ?? [:]
        let following = (connection["interface"] as? String).map { name in
            "following \(name)" + ((connection["kind"] as? String).map { " (\($0))" } ?? "")
        }
        lines.append(
            ["blinkengraphs \(o["version"] as? String ?? CLI.version)", following].compactMap { $0 }.joined(separator: " · "))
        if o["paused"] as? Bool == true { lines.append("⏸ Paused") }
        let findings = o["findings"] as? [[String: Any]] ?? []
        if findings.isEmpty { lines.append("Diagnostics are off") }
        for f in findings {
            // Paused and Checking judge nothing, so they get no tick (spec rules/verdict-state.md).
            let judges = !["Paused", "Checking"].contains(f["domain"] as? String ?? "")
            let mark = judges ? ["Ok": "✓", "Warn": "!", "Crit": "✗"][f["severity"] as? String ?? ""] ?? "·" : "·"
            lines.append("\(mark) \(f["headline"] as? String ?? "")")
        }
        let s = o["sections"] as? [String: [String: Any]] ?? [:]
        func n(_ section: String, _ key: String) -> Double? { (s[section]?[key] as? NSNumber)?.doubleValue }
        func pct(_ v: Double?) -> String { v.map { "\(Int($0.rounded()))%" } ?? "–" }
        func rate(_ v: Double?) -> String { v.map { Int64($0).formatted(.byteCount(style: .decimal)) + "/s" } ?? "–" }
        let pressure = (s["memory"]?["pressure"] as? String).map { " · \($0)" } ?? ""
        lines.append("")
        lines.append("CPU      \(pct(n("cpu", "busy")))")
        lines.append("Memory   \(pct(n("memory", "used")))\(pressure)")
        lines.append("Disk     \(pct(n("disk", "busy"))) · \(n("disk", "response_ms").map { "\(Int($0.rounded())) ms" } ?? "–")")
        lines.append("Network  ↓\(rate(n("net", "down"))) ↑\(rate(n("net", "up")))")
        for a in connection["addresses"] as? [String] ?? [] { lines.append("Address  \(a)") }
        let pub = o["public"] as? [String: String] ?? [:]
        for family in ["ipv4", "ipv6"] { if let a = pub[family] { lines.append("Public   \(a)") } }
        let probes = o["probes"] as? [[String: Any]] ?? []
        if !probes.isEmpty { lines.append("") }
        for p in probes {
            let name = "\(p["label"] as? String ?? "") (\(p["url"] as? String ?? ""))"
            let value: String
            if let reason = p["not_sent"] as? String {
                value = reason
            } else {
                let rtt = (p["rtt_ms"] as? NSNumber).map { "\(Int($0.doubleValue.rounded())) ms" } ?? "–"
                let loss = (p["loss"] as? NSNumber)?.doubleValue ?? 0
                value = loss > 0 ? "\(rtt) · \(pct(loss * 100)) loss" : rtt
            }
            lines.append("\(name)  \(value)")
        }
        return lines.joined(separator: "\n")
    }
}

/// Reads History's files directly, read-only beside the app's appends, so it works with no app
/// running (win ADR 0024).
enum ExportCommand {
    static func history() -> History {
        let fm = FileManager.default
        var records: [HistoryRecord] = []
        if let data = try? Data(contentsOf: Control.history.appendingPathComponent("archives.bin")) {
            records += HistoryCodec.decode(data)
        }
        let raw = Control.history.appendingPathComponent("raw", isDirectory: true)
        let files = (try? fm.contentsOfDirectory(at: raw, includingPropertiesForKeys: nil)) ?? []
        for url in files.sorted(by: {
            (Int($0.deletingPathExtension().lastPathComponent) ?? 0) < (Int($1.deletingPathExtension().lastPathComponent) ?? 0)
        }) {
            if let data = try? Data(contentsOf: url) { records += HistoryCodec.decode(data) }
        }
        var history = History(defaults: SpecDefaults.defaults)
        history.replay(records)
        // Steps that ended since the app last wrote count too.
        history.advance(now: Int(Date().timeIntervalSince1970))
        return history
    }

    /// Every Row of every Archive, oldest first within each series.
    static func rows(_ h: History) -> [RowRecord] {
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

    static func run(_ args: inout Arguments) {
        let format = args.option("--format") ?? "csv"
        guard format == "csv" || format == "jsonl" else { CLI.fail("--format is csv or jsonl", code: 2) }
        let since = args.option("--since").map { time($0, "--since") }
        let until = args.option("--until").map { time($0, "--until") }
        let glob = args.option("--series")
        let archive = args.option("--resolution").map(resolution)
        let path = args.list.first ?? "-"
        let rows = rows(history()).filter { r in
            (archive == nil || r.archive == archive) && (since.map { r.start >= $0 } ?? true)
                && (until.map { r.start < $0 } ?? true) && (glob.map { fnmatch($0, r.key, 0) == 0 } ?? true)
        }
        var text = format == "csv" ? Records.rowHeader : ""
        for r in rows {
            let record = Record.row(r)
            text += format == "csv" ? (record.csvLine ?? "") : record.jsonLine
        }
        if path == "-" {
            FileHandle.standardOutput.write(Data(text.utf8))
        } else {
            do { try Data(text.utf8).write(to: URL(fileURLWithPath: path)) } catch {
                CLI.fail("can't write \(path): \(error.localizedDescription)")
            }
            FileHandle.standardError.write(Data("wrote \(rows.count) rows to \(path)\n".utf8))
        }
    }

    static func series(json: Bool) {
        let rows = rows(history())
        let grouped = Dictionary(grouping: rows) { "\($0.key)\t\($0.interface)" }
        for (id, group) in grouped.sorted(by: { $0.key < $1.key }) {
            let parts = id.split(separator: "\t").map(String.init)
            let resolutions = Set(group.map(\.archive)).sorted().map { ["A1": "5m", "A2": "1h", "A3": "1d"][$0] ?? $0 }
            let first = RecordTime.seconds(group.map(\.start).min() ?? 0).rfc3339
            let last = RecordTime.seconds(group.map(\.start).max() ?? 0).rfc3339
            if json {
                let o: [String: Any] = [
                    "key": parts[0], "interface": parts[1], "resolutions": resolutions, "first": first, "last": last,
                    "rows": group.count,
                ]
                let data = (try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys])) ?? Data()
                print(String(decoding: data, as: UTF8.self))
            } else {
                print("\(parts[0])  \(parts[1])  \(resolutions.joined(separator: ","))  \(first) … \(last)  \(group.count) rows")
            }
        }
    }

    private static func time(_ s: String, _ flag: String) -> Int {
        guard let t = time(s) else { CLI.fail("\(flag): 24h, 7d or a UTC date", code: 2) }
        return t
    }

    private static func resolution(_ s: String) -> String {
        switch s {
        case "5m": return "A1"
        case "1h": return "A2"
        case "1d": return "A3"
        default: CLI.fail("--resolution is 5m, 1h or 1d", code: 2)
        }
    }

    /// `24h` or `7d` ago, or a UTC date or RFC 3339 time.
    static func time(_ s: String) -> Int? {
        let now = Int(Date().timeIntervalSince1970)
        if let n = Int(s.dropLast()), s.hasSuffix("h") { return now - n * 3600 }
        if let n = Int(s.dropLast()), s.hasSuffix("d") { return now - n * 86_400 }
        if let t = RecordTime(rfc3339: s) { return Int(t.ms / 1000) }
        return RecordTime(rfc3339: s + "T00:00:00Z").map { Int($0.ms / 1000) }
    }
}

/// Settings are the app's defaults domain; the running app sees a change at once, as its
/// Settings tab would make it (docs/adr/0007).
enum SettingsCommand {
    static let domain = Control.bundleID
    static let keys = [
        "appearance", "theme.light", "theme.dark", "panel.range", "panel.processSort", "diagnostics.via",
        "UpdatesIncludePrereleases",
        "SUEnableAutomaticChecks",
    ]

    static var store: UserDefaults { UserDefaults(suiteName: domain) ?? .standard }

    static func get(json: Bool, keys wanted: [String]) {
        let names = wanted.isEmpty ? keys : wanted
        var out: [String: Any] = [:]
        for k in names {
            if let v = store.object(forKey: k) { out[k] = v }
        }
        if json {
            let data = (try? JSONSerialization.data(withJSONObject: out, options: [.sortedKeys, .prettyPrinted])) ?? Data()
            print(String(decoding: data, as: UTF8.self))
        } else {
            for k in names { print("\(k) = \(out[k].map { "\($0)" } ?? "(default)")") }
        }
    }

    static func set(_ args: [String]) {
        guard !args.isEmpty else { CLI.fail("set --KEY=VALUE ...; keys: \(keys.joined(separator: ", "))", code: 2) }
        for arg in args {
            guard arg.hasPrefix("--"), let eq = arg.firstIndex(of: "=") else {
                CLI.fail("expected --KEY=VALUE, got \(arg)", code: 2)
            }
            let key = String(arg[arg.index(arg.startIndex, offsetBy: 2)..<eq])
            let value = String(arg[arg.index(after: eq)...])
            if key == "reset" {
                store.removeObject(forKey: value)
                continue
            }
            guard keys.contains(key) else { CLI.fail("unknown key \(key); keys: \(keys.joined(separator: ", "))", code: 2) }
            if store.object(forKey: key) is Bool || ["UpdatesIncludePrereleases", "SUEnableAutomaticChecks"].contains(key) {
                guard let b = Bool(value) else { CLI.fail("\(key) is true or false", code: 2) }
                store.set(b, forKey: key)
            } else {
                store.set(value, forKey: key)
            }
        }
    }
}

enum UpdateCommand {
    static func run(checkOnly: Bool) {
        guard !checkOnly else {
            check()
            return
        }
        guard let reply = Control.send(.init(command: .checkForUpdates)) else {
            CLI.fail("the app isn't running; run `blinkengraphs start`, then `blinkengraphs update`")
        }
        if let error = reply.error { CLI.fail(error) }
        print("The app is checking; it shows the update, if there is one.")
    }

    /// Reads the appcast the app reads, honoring Include Prereleases.
    private static func check() {
        guard let app = CLI.appBundle.flatMap(Bundle.init(url:)),
            let feed = (app.object(forInfoDictionaryKey: "SUFeedURL") as? String).flatMap(URL.init(string:))
        else { CLI.fail("this build doesn't update itself") }
        let build = Int(app.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0") ?? 0
        let prereleases = SettingsCommand.store.bool(forKey: "UpdatesIncludePrereleases")
        guard let data = try? Data(contentsOf: feed) else { CLI.fail("couldn't read \(feed)") }
        let items = Appcast.items(data).filter { prereleases || $0.channel == nil }
        guard let newest = items.max(by: { $0.build < $1.build }), newest.build > build else {
            print("You're up to date.")
            return
        }
        print("blinkengraphs \(newest.version) is available; run `blinkengraphs update`")
    }
}

/// The few appcast fields `update --check` needs.
enum Appcast {
    struct Item {
        var version: String
        var build: Int
        var channel: String?
    }

    static func items(_ data: Data) -> [Item] {
        final class Parser: NSObject, XMLParserDelegate {
            var items: [Item] = []
            var current: [String: String]?
            var text = ""
            func parser(
                _ p: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                attributes: [String: String]
            ) {
                if name == "item" { current = [:] }
                text = ""
            }
            func parser(_ p: XMLParser, foundCharacters s: String) { text += s }
            func parser(_ p: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
                if name == "item", let c = current {
                    items.append(
                        Item(
                            version: c["sparkle:shortVersionString"] ?? "?", build: Int(c["sparkle:version"] ?? "") ?? 0,
                            channel: c["sparkle:channel"]))
                    current = nil
                } else if current != nil {
                    current?[name] = text.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
        }
        let parser = Parser()
        let xml = XMLParser(data: data)
        xml.delegate = parser
        xml.parse()
        return parser.items
    }
}

/// The spec's defaults, bundled in the app beside this command.
enum SpecDefaults {
    static let defaults: Defaults = {
        guard let app = CLI.appBundle.flatMap(Bundle.init(url:)),
            let shared = app.url(forResource: "defaults", withExtension: "json").flatMap({ try? Data(contentsOf: $0) }),
            let override = app.url(forResource: "defaults.override", withExtension: "json").flatMap({ try? Data(contentsOf: $0) }
            ),
            let d = try? Defaults.decode(shared, override: override)
        else { CLI.fail("can't read the spec's defaults from Blinkengraphs.app") }
        return d
    }()
}
