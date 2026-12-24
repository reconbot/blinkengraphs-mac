import BlinkengraphsCore
import BlinkengraphsNet
import Network

/// The default route as `NWPathMonitor` reports it, for the kit's `ProbeEngine` and the Panel.
struct PathState: Equatable, Sendable {
    var route = RoutePath()
    /// Wi-Fi, Ethernet, Cellular: what the Connection card calls the Followed Adapter.
    var kind: String?

    init() {}

    init(_ path: NWPath) {
        let first = path.availableInterfaces.first
        let name = first?.name
        let gateway = LinkWatcher.gateway(of: path)
        route = RoutePath(
            satisfied: path.status == .satisfied, link: Link(interface: name ?? "none", gateway: gateway),
            interfaceName: name, gateway: gateway, ipv4: path.supportsIPv4, ipv6: path.supportsIPv6,
            // utun and ipsec are tunnels: a VPN, iCloud Private Relay or a Tailscale exit node.
            vpn: name.map { $0.hasPrefix("utun") || $0.hasPrefix("ipsec") } ?? false)
        kind = first.map { Self.kind($0.type) }
    }

    static func kind(_ type: NWInterface.InterfaceType) -> String {
        switch type {
        case .wifi: "Wi-Fi"
        case .wiredEthernet: "Ethernet"
        case .cellular: "Cellular"
        case .loopback: "Loopback"
        default: "Other"
        }
    }
}
