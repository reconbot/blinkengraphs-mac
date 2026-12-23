/// A release's version, `1.6.0` or `1.6.1-prerelease.52` (docs/adr/0005).
public struct Version: Comparable, Sendable {
    let core: [Int]
    /// The prerelease's build number; nil for a release, which ranks above its prereleases.
    let prerelease: Int?

    /// Nil for a version the release workflow doesn't make.
    public init?(_ text: String) {
        let parts = text.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        let numbers = parts[0].split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard numbers.count == 3, !numbers.contains(nil) else { return nil }
        core = numbers.compactMap { $0 }
        guard parts.count == 2 else {
            prerelease = nil
            return
        }
        let word = "prerelease."
        guard parts[1].hasPrefix(word), let n = Int(parts[1].dropFirst(word.count)) else { return nil }
        prerelease = n
    }

    public static func < (a: Version, b: Version) -> Bool {
        if a.core != b.core { return a.core.lexicographicallyPrecedes(b.core) }
        return (a.prerelease ?? .max) < (b.prerelease ?? .max)
    }
}
