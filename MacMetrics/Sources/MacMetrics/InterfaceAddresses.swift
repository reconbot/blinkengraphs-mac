import Darwin

/// The IPv4 and IPv6 addresses an interface holds, IPv4 first, link-local IPv6 left out.
public enum InterfaceAddresses {
    public static func read(_ name: String) -> [String] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0 else { return [] }
        defer { freeifaddrs(head) }
        var v4: [String] = []
        var v6: [String] = []
        var cursor = head
        while let ifa = cursor?.pointee {
            defer { cursor = ifa.ifa_next }
            guard String(cString: ifa.ifa_name) == name, let addr = ifa.ifa_addr else { continue }
            let family = Int32(addr.pointee.sa_family)
            guard family == AF_INET || family == AF_INET6 else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0
            else { continue }
            let text = String(cString: host)
            if family == AF_INET { v4.append(text) } else if !text.hasPrefix("fe80") { v6.append(text) }
        }
        return v4 + v6
    }
}
