import Foundation

/// A release newer than the running app, with the change log since it, newest first.
public struct Offer: Equatable, Sendable {
    public var version: String
    /// The release's page on GitHub: its full notes and its zip.
    public var page: URL
    public var notes: [Notes]

    public init(version: String, page: URL, notes: [Notes]) {
        self.version = version
        self.page = page
        self.notes = notes
    }

    /// Twenty releases reach past the five kept prereleases to the newest stable ones.
    public static let list = URL(string: "https://api.github.com/repos/reconbot/blinkengraphs-mac/releases?per_page=20")!

    private struct Release: Decodable {
        var tagName: String
        var draft: Bool?
        var prerelease: Bool?
        var htmlUrl: URL
        var body: String?
        var assets: [Asset]?
        struct Asset: Decodable { var name: String }
    }

    /// The newest release in GitHub's release list newer than `current`, skipping drafts,
    /// prereleases unless `prereleases`, and any without its zip. Throws when `json` isn't the list.
    public static func pick(_ json: Data, current: String, prereleases: Bool) throws -> Offer? {
        guard let running = Version(current) else { return nil }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let newer: [(version: Version, name: String, release: Release)] =
            try decoder.decode([Release].self, from: json)
            .compactMap { r in
                let name = r.tagName.hasPrefix("v") ? String(r.tagName.dropFirst()) : r.tagName
                guard r.draft != true, let v = Version(name), v > running else { return nil }
                return (v, name, r)
            }
            .sorted { $0.version > $1.version }
        guard
            let best = newer.first(where: { r in
                (prereleases || r.release.prerelease != true) && r.release.htmlUrl.host() == "github.com"
                    && (r.release.assets ?? []).contains { $0.name == "blinkengraphs-\(r.name)-mac.zip" }
            })
        else { return nil }
        // A prerelease's notes cover everything since the last release, so only the offered one's are shown.
        let notes =
            newer
            .filter { $0.name == best.name || ($0.release.prerelease != true && $0.version < best.version) }
            .map { Notes(version: $0.name, body: $0.release.body ?? "") }
        return Offer(version: best.name, page: best.release.htmlUrl, notes: notes)
    }
}
