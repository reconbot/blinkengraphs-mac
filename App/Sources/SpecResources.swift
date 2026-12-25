import BlinkengraphsCore
import BlinkengraphsNet
import Foundation

enum SpecResources {
    static let defaults: Defaults = load("defaults") { shared in
        try Defaults.decode(shared, override: data("defaults.override"))
    }
    /// The blinkengraphs Theme: dark and light colors at the same paths (spec tokens/README.md).
    static let theme: Theme = load("blinkengraphs.tokens") { dark in
        try Theme.blinkengraphs(tokens: dark, light: data("blinkengraphs.light.tokens"))
    }
    /// The files of the spec's `tokens/themes/`, bundled as the folder `themes`.
    static let shippedThemes: [Data] = (Bundle.main.urls(forResourcesWithExtension: "json", subdirectory: "themes") ?? [])
        .sorted { $0.lastPathComponent < $1.lastPathComponent }
        .compactMap { try? Data(contentsOf: $0) }
    /// The pinned spec's release, from release-please's manifest.
    /// Soft-fails to "unknown": Xcode may skip dot-files when copying resources.
    static let specVersion: String =
        Bundle.main.url(forResource: ".release-please-manifest", withExtension: "json")
        .flatMap { try? Data(contentsOf: $0) }
        .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: String] }?["."] ?? "unknown"

    /// The Probes this app runs: every local scheme, which `Monitor` samples, and the network
    /// Probes the kit's `ProbeEngine` can send. A `via` names a kind of
    /// adapter; there is no TCP Hop Trace, and only the DNS record types it can encode, as on iOS.
    static func supports(_ probe: Probe) -> Bool {
        probe.scheme.isLocal
            || ((probe.via.map { via in LinkWatcher.kinds.contains { $0.rawValue == via } } ?? true) && probe.traceTCPPort == nil
                && (probe.scheme != .dns || DNSRecord.code(probe.recordType) != nil))
    }

    private static func load<T>(_ name: String, _ decode: (Data) throws -> T) -> T {
        guard let value = try? decode(data(name)) else { fatalError("\(name).json missing or invalid") }
        return value
    }

    private static func data(_ name: String) -> Data {
        guard let url = Bundle.main.url(forResource: name, withExtension: "json"),
            let data = try? Data(contentsOf: url)
        else { fatalError("\(name).json missing from the bundle; run `git submodule update --init`") }
        return data
    }
}
