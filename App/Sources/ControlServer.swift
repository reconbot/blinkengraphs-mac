import AppKit
import BlinkengraphsCore
import Darwin
import Foundation

/// Serves the command line (docs/adr/0009). Each connection is one request and one reply,
/// answered on the main actor, where the Monitor lives.
@MainActor
final class ControlServer {
    private let monitor: Monitor
    private let updates: Updates
    private var listener: Int32 = -1
    private var source: DispatchSourceRead?
    private let queue = DispatchQueue(label: "blinkengraphs.control")

    init(monitor: Monitor, updates: Updates) {
        self.monitor = monitor
        self.updates = updates
    }

    func start() {
        try? FileManager.default.createDirectory(
            at: Control.folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard var addr = Control.address() else { return }
        // A socket left by a crash holds the name; nothing else should be listening on it, since
        // a second copy of the app would have quit before getting here.
        unlink(Control.socket.path)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return }
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard bound == 0, chmod(Control.socket.path, 0o600) == 0, listen(fd, 8) == 0 else {
            close(fd)
            return
        }
        listener = fd
        source = Self.accepting(fd, on: queue) { [weak self] request in
            await self?.answer(request)
        }
    }

    // Built outside the main actor: the handler runs on `queue`, and a closure formed in a
    // main-actor method would trap there under Swift 6's isolation checks.
    private nonisolated static func accepting(
        _ fd: Int32, on queue: DispatchQueue, _ answer: @escaping @Sendable (Control.Request) async -> Control.Reply?
    ) -> DispatchSourceRead {
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler {
            let client = accept(fd, nil, nil)
            if client >= 0 { serve(client, answer) }
        }
        source.resume()
        return source
    }

    func stop() {
        source?.cancel()
        if listener >= 0 { close(listener) }
        unlink(Control.socket.path)
    }

    private nonisolated static func serve(
        _ client: Int32, _ answer: @escaping @Sendable (Control.Request) async -> Control.Reply?
    ) {
        var tv = timeval(tv_sec: 5, tv_usec: 0)
        setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        guard Control.peerIsMe(client), let line = Control.readLine(client),
            let request = try? JSONDecoder().decode(Control.Request.self, from: line)
        else {
            close(client)
            return
        }
        Task {
            if let reply = await answer(request), var data = try? JSONEncoder().encode(reply) {
                data.append(0x0A)
                _ = Control.writeAll(client, data)
            }
            close(client)
        }
    }

    private func answer(_ request: Control.Request) -> Control.Reply? {
        var reply = Control.Reply(
            protocolVersion: Control.protocolVersion, version: AppVersion.display, pid: getpid(), status: nil, error: nil)
        switch request.command {
        case .hello: break
        case .status: reply.status = StatusReport.json(monitor)
        case .checkForUpdates:
            if updates.installs { updates.install() } else { reply.error = "this build doesn't update itself" }
        case .quit:
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
        return reply
    }
}

/// What `status --json` prints: the spec's Verdict record, with the Sections and the
/// connection beside it, as Windows does (win ADR 0043).
enum StatusReport {
    @MainActor static func json(_ monitor: Monitor) -> String {
        let record = Record.verdict(
            VerdictRecord(at: .seconds(Int(Date().timeIntervalSince1970)), findings: monitor.findings)
        ).jsonLine
        var object = (try? JSONSerialization.jsonObject(with: Data(record.utf8))) as? [String: Any] ?? [:]
        let r = monitor.reading
        let worst = (r?.disk.disks ?? []).max { $0.busy < $1.busy }
        let latency = monitor.meteredProbe.flatMap { monitor.network?.stats[$0] }
        var memory = present(["used": r?.memoryUsed.map { $0 * 100 }, "page_ins": r?.memory.pageIns])
        if let pressure = r?.memory.pressure { memory["pressure"] = pressure.rawValue }
        object["sections"] = [
            "cpu": present(["busy": r?.cpu.busy]),
            "memory": memory,
            "disk": present(["busy": worst?.busy, "response_ms": worst?.responseMs]),
            "net": present(["down": r?.net.down, "up": r?.net.up]),
            "latency": present(["rtt_ms": latency?.rttMs, "loss": latency?.loss]),
        ]
        var connection: [String: Any] = ["addresses": monitor.addresses]
        if let name = monitor.followedAdapter { connection["interface"] = name }
        if let kind = monitor.followedKind { connection["kind"] = kind }
        object["connection"] = connection
        if let shot = monitor.network {
            object["probes"] = monitor.layout.cards.map { e -> [String: Any] in
                var p: [String: Any] = ["label": e.label, "url": e.probe.url]
                if let reason = shot.notSent[e.probe] { p["not_sent"] = reason.rawValue }
                if let st = shot.stats[e.probe] {
                    p["loss"] = st.loss
                    if let rtt = st.rttMs { p["rtt_ms"] = rtt }
                }
                return p
            }
            var pub: [String: String] = [:]
            for (family, r) in shot.publicAddress { pub[family.rawValue] = r.address }
            object["public"] = pub
        }
        object["paused"] = monitor.paused
        object["version"] = AppVersion.display
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data("{}".utf8)
        return String(decoding: data, as: UTF8.self)
    }

    /// The values that exist; a reader treats a missing key as no value (spec rules/records.md).
    private static func present(_ values: [String: Double?]) -> [String: Any] {
        values.compactMapValues { $0 }
    }
}
