import BlinkengraphsCore
import BlinkengraphsNet
import Foundation

/// `blinkengraphs probe [URL ...]`: a live round-trip graph per Probe, as gping draws, above the
/// hops of each Hop Trace, as mtr lists them (win ADR 0040). Piped, or with `--json`, stdout gets
/// one spec Result record per Round instead (win ADR 0043). It sends on its own and needs no app.
enum ProbeCommand {
    /// What a bare `blinkengraphs probe` measures: the Gateway, Cloudflare and the path to it.
    static let fallback = ["gateway", "1.1.1.1", "trace://1.1.1.1"]

    struct Target {
        var probe: Probe
        var address: String?
        /// The Link its `via` names; nil without one, or while that adapter isn't up.
        var link: LinkPath?
        var results: [ProbeResult] = []
        var trace: HopTrace?
    }

    static func run(urls: [String], count: Int?, every: Double, plain: Bool, json: Bool) async {
        let defaults = SpecDefaults.defaults
        var targets: [Target] = []
        for text in urls.isEmpty ? fallback : urls {
            guard let probe = parse(text, dnsQueryName: defaults.dnsQueryName) else {
                CLI.fail(
                    "\(text): not a Probe URL; try icmp://host, tcp://host:port, dns://host, https://host/ or trace://host",
                    code: 2)
            }
            guard probe.scheme != .public, !probe.scheme.isLocal else {
                CLI.fail("\(text): probe sends network Probes only", code: 2)
            }
            var link: LinkPath?
            if let via = probe.via {
                guard let kind = LinkWatcher.kinds.first(where: { $0.rawValue == via }) else {
                    CLI.fail("\(text): via is \(LinkWatcher.kinds.map(\.rawValue).joined(separator: " or "))", code: 2)
                }
                link = await LinkWatcher.current(kind)
            }
            let gatewayOnLink = probe.isGateway && probe.via != nil
            var t = Target(probe: probe, address: gatewayOnLink ? link?.gateway : address(of: probe), link: link)
            if probe.scheme == .trace {
                t.trace = HopTrace(
                    hopWindow: defaults.hopTrace.hopWindow, latencyWindow: defaults.hopTrace.latencyWindow)
            }
            targets.append(t)
        }
        let records = json || isatty(STDOUT_FILENO) == 0
        let live = !records && !plain
        let runners = ProbeRunners(dnsQueryName: defaults.dnsQueryName, systemDNSDomain: defaults.systemDNSDomain)
        var names: [String: String] = [:]
        var round = 0
        while count.map({ round < $0 }) ?? true {
            let start = Date().timeIntervalSince1970
            let maxTtl = defaults.hopTrace.maxTtl
            let outcomes = await withTaskGroup(of: (Int, ProbeOutcome, [HopResult]).self) { group in
                for (i, t) in targets.enumerated() {
                    group.addTask {
                        let (outcome, hops) = await send(t, runners: runners, maxTtl: maxTtl)
                        return (i, outcome, hops)
                    }
                }
                var out: [(Int, ProbeOutcome, [HopResult])] = []
                for await o in group { out.append(o) }
                return out.sorted { $0.0 < $1.0 }
            }
            for (i, outcome, hops) in outcomes {
                let rtt: Double? = if case .success(let ms, _) = outcome { ms } else { nil }
                // A Round that sent nothing is no loss (spec rules/probe-stats.md).
                if !notSent(outcome) { targets[i].results.append(ProbeResult(at: start, rttMs: rtt)) }
                targets[i].trace?.record(sweep: hops)
                if records { print(record(outcome, probe: targets[i].probe, at: start).jsonLine, terminator: "") }
                if plain { print("\(targets[i].probe.url)  \(describe(outcome))") }
            }
            for addr in Set(targets.flatMap { $0.trace?.table.compactMap(\.addr) ?? [] }) where names[addr] == nil {
                names[addr] = await offPool { Sockets.reverseDNS(addr) } ?? addr
            }
            if live { print("\u{1B}[2J\u{1B}[H" + screen(targets, names: names, now: start), terminator: "") }
            fflush(stdout)
            round += 1
            let wait = start + every - Date().timeIntervalSince1970
            if wait > 0, count.map({ round < $0 }) ?? true { try? await Task.sleep(for: .seconds(wait)) }
        }
        if !records { print(report(targets, names: names)) }
    }

    /// A spec URL; a bare host or `gateway` is ICMP.
    static func parse(_ text: String, dnsQueryName: String) -> Probe? {
        if text.contains("://") { return Probe(text, dnsQueryName: dnsQueryName) }
        let host = text.contains(":") && !text.hasPrefix("[") ? "[\(text)]" : text
        return Probe("icmp://\(host)")
    }

    /// The address to send to: the default route's Gateway, a literal, or the resolver's answer.
    static func address(of probe: Probe) -> String? {
        if probe.isSystemDNS { return "" }
        if probe.isGateway { return gateway() }
        if probe.literalFamily != nil { return probe.host }
        return Sockets.resolve(probe.host, family: probe.family)
    }

    /// The IPv4 Gateway of the default route, from route(8).
    static func gateway() -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/sbin/route")
        p.arguments = ["-n", "get", "default"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        p.waitUntilExit()
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        return text.split(separator: "\n").lazy.compactMap { line -> String? in
            let parts = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            return parts.count == 2 && parts[0] == "gateway" ? parts[1] : nil
        }.first
    }

    /// One Round: a Probe's outcome, or a Hop Trace's sweep, every TTL at once.
    static func send(_ t: Target, runners: ProbeRunners, maxTtl: Int) async -> (ProbeOutcome, [HopResult]) {
        // Never another adapter in its place (spec rules/probe.md, `via`).
        if t.probe.via != nil, t.link == nil { return (.notSent(.unreachable), []) }
        guard let address = t.address else { return (.notSent(.unresolved), []) }
        let interface = t.link?.index ?? 0
        guard t.probe.scheme == .trace else {
            let run = ProbeRun(
                probe: t.probe, address: address, interface: interface, kind: t.link?.kind, timeout: .seconds(1), role: nil)
            return (await runners.run(run), [])
        }
        let hops = await withTaskGroup(of: HopResult.self) { group in
            for ttl in 1...maxTtl {
                group.addTask {
                    switch await offPool({
                        Sockets.echo(to: address, ttl: Int32(ttl), interface: interface, timeout: .seconds(1))
                    }) {
                    case .reply(let from, let kind, let ms):
                        HopResult(ttl: ttl, addr: from, rttMs: ms, reached: kind == .echoReply)
                    case .timeout, .sendFailed: HopResult(ttl: ttl, addr: nil, rttMs: nil, reached: false)
                    }
                }
            }
            var out: [HopResult] = []
            for await h in group { out.append(h) }
            return out
        }
        // Past the host every TTL answers; keep the lowest that reached it.
        let end = hops.filter(\.reached).map(\.ttl).min() ?? maxTtl
        let path = hops.filter { $0.ttl <= end }
        return (HopTrace.roundRTT(path).map { .success(ms: $0) } ?? .failure, path)
    }

    static func record(_ outcome: ProbeOutcome, probe: Probe, at t: Double) -> Record {
        let at = RecordTime.milliseconds(Int64(t * 1000))
        switch outcome {
        case .success(let ms, _): return .result(ResultRecord(at: at, probe: probe.url, status: .success, rttMs: ms))
        case .failure: return .result(ResultRecord(at: at, probe: probe.url, status: .failure, reason: "timeout"))
        case .notSent(let reason):
            let r: SkippedRecord.Reason =
                switch reason {
                case .denied: .denied
                case .unresolved: .unresolved
                case .unreachable: .noRoute
                }
            return .skipped(SkippedRecord(at: at, probe: probe.url, reason: r))
        }
    }

    static func notSent(_ outcome: ProbeOutcome) -> Bool {
        if case .notSent = outcome { return true }
        return false
    }

    static func describe(_ outcome: ProbeOutcome) -> String {
        switch outcome {
        case .success(let ms, _): String(format: "%.1f ms", ms)
        case .failure: "lost"
        case .notSent(let reason): reason.rawValue
        }
    }

    /// Each Probe's line of bars, newest at the right, under its latency and loss; then the hops.
    static func screen(_ targets: [Target], names: [String: String], now: Double) -> String {
        var w = winsize()
        let width = ioctl(STDOUT_FILENO, TIOCGWINSZ, &w) == 0 && w.ws_col > 40 ? Int(w.ws_col) : 80
        let bars = Array("▁▂▃▄▅▆▇█")
        var lines: [String] = []
        for t in targets {
            let shown = t.results.suffix(width - 2)
            let top = shown.compactMap(\.rttMs).max() ?? 1
            let graph = shown.map { r -> String in
                guard let ms = r.rttMs else { return "\u{1B}[31m×\u{1B}[0m" }
                return String(bars[min(Int(ms / top * Double(bars.count - 1)), bars.count - 1)])
            }.joined()
            lines.append("\(t.probe.url)  \(summary(t, now: now))")
            lines.append("  " + graph)
            if let trace = t.trace { lines += hopLines(trace, names: names) }
            lines.append("")
        }
        lines.append("Ctrl+C to stop")
        return lines.joined(separator: "\n") + "\n"
    }

    static func summary(_ t: Target, now: Double) -> String {
        if let via = t.probe.via, t.link == nil { return "\(via) isn't connected" }
        guard t.address != nil else { return "unresolved" }
        guard
            let s =
                ProbeStats.of(t.results, now: now + 1, windowSeconds: 60, latencySeconds: 60, rawSeconds: .infinity)
        else { return "–" }
        let rtt = s.rttMs.map { String(format: "%.1f ms", $0) } ?? "–"
        let jitter = s.jitterMs.map { String(format: " ± %.1f", $0) } ?? ""
        return "\(rtt)\(jitter) · \(Int((s.loss * 100).rounded()))% loss"
    }

    static func hopLines(_ trace: HopTrace, names: [String: String]) -> [String] {
        func ms(_ v: Double?) -> String { v.map { String(format: "%6.1f", $0) } ?? "     –" }
        var out = ["   #  Host                                      Loss    Last     Avg    Best   Worst"]
        for h in trace.table {
            let host = h.addr.map { names[$0] ?? $0 } ?? "*"
            let padded = host.count > 40 ? String(host.prefix(39)) + "…" : host.padding(toLength: 40, withPad: " ", startingAt: 0)
            let loss = String(format: "%5.0f%%", h.loss * 100)
            out.append(
                String(format: "  %2d  ", h.ttl) + padded
                    + "  \(loss)  \(ms(h.lastMs))  \(ms(h.avgMs))  \(ms(h.bestMs))  \(ms(h.worstMs))")
        }
        return out
    }

    /// After the last Round: each Probe's totals, as ping ends, and its hops.
    static func report(_ targets: [Target], names: [String: String]) -> String {
        var lines = [""]
        for t in targets {
            let rtts = t.results.compactMap(\.rttMs)
            let loss = t.results.isEmpty ? 0 : 100 * (1 - Double(rtts.count) / Double(t.results.count))
            var line = "\(t.probe.url): \(t.results.count) sent, \(Int(loss.rounded()))% loss"
            if let lo = rtts.min(), let hi = rtts.max() {
                line += String(format: ", min/avg/max %.1f/%.1f/%.1f ms", lo, rtts.reduce(0, +) / Double(rtts.count), hi)
            }
            lines.append(line)
            if let trace = t.trace { lines += hopLines(trace, names: names) }
        }
        return lines.joined(separator: "\n")
    }
}

/// `blinkengraphs linkcheck [--raw]`: a Markdown report of what the Probes see on this Mac:
/// each interface, which one the default route and each Diagnostics host take, and an echo to
/// each host pinned to each interface and unpinned, so a blocked Link reads apart from loss
/// (win research 08). Addresses that could identify the network are masked unless `--raw`.
enum LinkcheckCommand {
    static func run(raw: Bool) async {
        let defaults = SpecDefaults.defaults
        let hosts = defaults.diagnostics.members.map(\.entry.url)
            .filter { $0.scheme == .icmp }
            .compactMap { p in ProbeCommand.address(of: p).map { (p, $0) } }
        let interfaces = Self.interfaces()
        func show(_ a: String) -> String { raw ? a : mask(a) }
        var lines = ["# blinkengraphs linkcheck", "", "blinkengraphs \(CLI.version), \(Date().formatted(.iso8601))", ""]
        lines += ["## Interfaces", "", "| Interface | Index | Addresses |", "|---|---|---|"]
        for i in interfaces {
            lines.append("| \(i.name) | \(i.index) | \(i.addresses.map(show).joined(separator: ", ")) |")
        }
        let gateway = ProbeCommand.gateway()
        lines += ["", "## Routes", "", "Default route Gateway: \(gateway.map(show) ?? "none")", ""]
        lines += ["| Host | Routed through |", "|---|---|"]
        for (p, a) in hosts { lines.append("| \(p.url) | \(Sockets.routeInterface(to: a) ?? "no route") |") }
        lines += [
            "", "## Echo per interface", "", "| Host | Unpinned | " + interfaces.map(\.name).joined(separator: " | ") + " |",
        ]
        lines.append("|---|---|" + String(repeating: "---|", count: interfaces.count))
        for (p, a) in hosts {
            var cells = [await echo(a, interface: 0)]
            for i in interfaces { cells.append(await echo(a, interface: i.index)) }
            lines.append("| \(p.url) | " + cells.joined(separator: " | ") + " |")
        }
        print(lines.joined(separator: "\n"))
    }

    struct Interface {
        var name: String
        var index: UInt32
        var addresses: [String]
    }

    /// Up, non-loopback interfaces with an address, in index order.
    static func interfaces() -> [Interface] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return [] }
        defer { freeifaddrs(list) }
        var out: [String: [String]] = [:]
        for p in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let flags = Int32(p.pointee.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0, let sa = p.pointee.ifa_addr else { continue }
            let family = Int32(sa.pointee.sa_family)
            guard family == AF_INET || family == AF_INET6 else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0
            else { continue }
            out[String(cString: p.pointee.ifa_name), default: []].append(String(cString: host))
        }
        return out.map { Interface(name: $0.key, index: if_nametoindex($0.key), addresses: $0.value) }
            .sorted { $0.index < $1.index }
    }

    static func echo(_ address: String, interface: UInt32) async -> String {
        switch await offPool({ Sockets.echo(to: address, interface: interface, timeout: .seconds(1)) }) {
        case .reply(_, .echoReply, let ms): String(format: "%.1f ms", ms)
        case .reply: "unexpected reply"
        case .timeout: "timeout"
        case .sendFailed(let e): String(cString: strerror(e))
        }
    }

    /// Keeps a private IPv4 address and an IPv6 link-local one; masks the host part of the rest.
    static func mask(_ a: String) -> String {
        if a.contains(":") { return a.hasPrefix("fe80") ? a : a.split(separator: ":").prefix(2).joined(separator: ":") + ":…" }
        let o = a.split(separator: ".").compactMap { Int($0) }
        guard o.count == 4 else { return a }
        let isPrivate = o[0] == 10 || (o[0] == 172 && (16...31).contains(o[1])) || (o[0] == 192 && o[1] == 168)
        return isPrivate ? a : "\(o[0]).\(o[1]).x.x"
    }
}
