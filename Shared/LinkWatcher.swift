import BlinkengraphsCore
import BlinkengraphsNet
import Network

/// Each kind of adapter's Link, for a Probe whose `via` names one (spec rules/probe.md,
/// "Parameters"). One monitor per kind sees an adapter that isn't carrying the default route.
final class LinkWatcher: Sendable {
    /// What a Mac's Probes can be set to.
    static let kinds: [LinkKind] = [.wifi, .wired]
    private let monitors = LinkWatcher.kinds.map { ($0, LinkWatcher.monitor($0)) }

    /// Reports each kind's Link, or nil when that kind has no working path.
    func start(_ onChange: @escaping @Sendable (LinkKind, LinkPath?) -> Void) {
        for (kind, monitor) in monitors {
            monitor.pathUpdateHandler = { onChange(kind, LinkWatcher.link(kind, $0)) }
            monitor.start(queue: .main)
        }
    }

    /// The Link of one kind now, for a command that runs once.
    static func current(_ kind: LinkKind) async -> LinkPath? {
        for await path in monitor(kind) { return link(kind, path) }
        return nil
    }

    private static func monitor(_ kind: LinkKind) -> NWPathMonitor {
        switch kind {
        case .wifi: NWPathMonitor(requiredInterfaceType: .wifi)
        case .wired: NWPathMonitor(requiredInterfaceType: .wiredEthernet)
        case .cellular: NWPathMonitor(requiredInterfaceType: .cellular)
        }
    }

    private static func link(_ kind: LinkKind, _ path: NWPath) -> LinkPath? {
        guard path.status == .satisfied, let i = path.availableInterfaces.first else { return nil }
        let gateway = Self.gateway(of: path)
        return LinkPath(
            kind: kind, link: Link(interface: i.name, gateway: gateway), index: UInt32(i.index), gateway: gateway,
            ipv4: path.supportsIPv4, ipv6: path.supportsIPv6)
    }

    /// The path's IPv4 Gateway, when it is a router (spec rules/probe.md, "Hosts").
    static func gateway(of path: NWPath) -> String? {
        path.gateways.lazy.compactMap { endpoint -> String? in
            guard case .hostPort(.ipv4(let a), _) = endpoint else { return nil }
            let ip = a.rawValue.map(String.init).joined(separator: ".")
            return Gateway.isRouter(ip) ? ip : nil
        }.first
    }
}
