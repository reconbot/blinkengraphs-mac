import Darwin
import Foundation

/// The command line's line to the running app (docs/adr/0009): a Unix socket in the user's own
/// Application Support folder, one JSON request line in, one JSON reply line out.
enum Control {
    /// Bumped only for a change an older side can't ignore; new optional fields don't bump it.
    static let protocolVersion = 1
    static let bundleID = "io.github.reconbot.blinkengraphs"

    static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("blinkengraphs", isDirectory: true)
    }
    static var socket: URL { folder.appendingPathComponent("control.sock") }
    static var history: URL { folder.appendingPathComponent("history", isDirectory: true) }

    struct Request: Codable {
        enum Command: String, Codable {
            case hello, status, quit
            case checkForUpdates = "check_for_updates"
        }
        var command: Command
        var protocolVersion = Control.protocolVersion
    }

    /// Every reply starts with who answered, so either side can refuse a mismatch.
    struct Reply: Codable {
        var protocolVersion: Int
        var version: String
        var pid: Int32
        /// The status object, as `status --json` prints it.
        var status: String?
        var error: String?
    }

    /// `sockaddr_un` for the socket path; nil when the path is too long for it.
    static func address() -> sockaddr_un? {
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let path = socket.path.utf8CString
        guard path.count <= MemoryLayout.size(ofValue: addr.sun_path) else { return nil }
        withUnsafeMutableBytes(of: &addr.sun_path) { raw in
            path.withUnsafeBytes { raw.copyMemory(from: $0) }
        }
        return addr
    }

    /// Sends one request and reads one reply line; nil when no app is listening.
    static func send(_ request: Request, timeout: TimeInterval = 5) -> Reply? {
        guard var addr = address() else { return nil }
        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var tv = timeval(tv_sec: Int(timeout), tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        let connected = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard connected == 0, peerIsMe(fd) else { return nil }
        guard var line = try? JSONEncoder().encode(request) else { return nil }
        line.append(0x0A)
        guard writeAll(fd, line) else { return nil }
        return readLine(fd).flatMap { try? JSONDecoder().decode(Reply.self, from: $0) }
    }

    /// Only a process of this same user may be on the other end (as Tailscale's safesocket checks).
    static func peerIsMe(_ fd: Int32) -> Bool {
        var uid: uid_t = 0
        var gid: gid_t = 0
        return getpeereid(fd, &uid, &gid) == 0 && uid == getuid()
    }

    static func writeAll(_ fd: Int32, _ data: Data) -> Bool {
        data.withUnsafeBytes { raw in
            var sent = 0
            while sent < raw.count {
                let n = write(fd, raw.baseAddress! + sent, raw.count - sent)
                if n <= 0 { return false }
                sent += n
            }
            return true
        }
    }

    /// Reads up to the first newline, at most 1 MB.
    static func readLine(_ fd: Int32) -> Data? {
        var out = Data()
        var byte: UInt8 = 0
        while out.count < 1 << 20 {
            let n = read(fd, &byte, 1)
            if n <= 0 { return out.isEmpty ? nil : out }
            if byte == 0x0A { return out }
            out.append(byte)
        }
        return nil
    }
}
