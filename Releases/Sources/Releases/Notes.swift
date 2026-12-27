import Foundation

/// One release's changes: its body on GitHub cut down to what changed (docs/adr/0015).
public struct Notes: Equatable, Sendable {
    /// The changes under one heading, such as Features.
    public struct Group: Equatable, Sendable {
        public var title: String
        public var items: [String]
        public init(title: String, items: [String]) {
            self.title = title
            self.items = items
        }
    }

    public var version: String
    /// In the release's order; empty for a release that names no change.
    public var groups: [Group]

    public init(version: String, groups: [Group]) {
        self.version = version
        self.groups = groups
    }

    /// Reads a body as release-please and `prerelease_notes.py` write it: `###` headings over `*`
    /// items. The screenshots and install help after them are left out.
    public init(version: String, body: String) {
        var groups: [Group] = []
        var inside = false
        for line in body.split(whereSeparator: \.isNewline) {
            if line.hasPrefix("### ") {
                // "### ⚠ BREAKING CHANGES"
                let title = line.drop { !$0.isLetter && !$0.isNumber }.trimmingCharacters(in: .whitespaces)
                groups.append(Group(title: title == "BREAKING CHANGES" ? "Breaking changes" : title, items: []))
                inside = true
            } else if line.hasPrefix("## ") || line.hasPrefix("<!--") {
                inside = false
            } else if inside, line.hasPrefix("* ") || line.hasPrefix("- ") {
                let item = Self.plain(line.dropFirst(2).prefix(Self.longestItem))
                if !item.isEmpty { groups[groups.count - 1].items.append(item) }
            }
        }
        self.init(version: version, groups: groups.filter { !$0.items.isEmpty })
    }

    /// Finding the links in an item takes time that grows with the square of its length.
    private static let longestItem = 1000

    /// "**panel:** the Panel … ([#44](…)) ([bd280bd](…))" as "The Panel …".
    static func plain(_ item: Substring) -> String {
        var s = item
        // The commit's scope names a part of the code, not of the app.
        if s.hasPrefix("**"), let scope = s.range(of: ":** ") { s = s[scope.upperBound...] }
        // The issue and commit links release-please ends an item with.
        if let end = [" ([", ", closes [#"].compactMap({ s.range(of: $0)?.lowerBound }).min() { s = s[..<end] }
        let text = String(s).replacing(/\[([^\[\]]*)\]\([^)]*\)/) { $0.output.1 }
            .replacing("`", with: "").replacing("**", with: "")
            .trimmingCharacters(in: .whitespaces)
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}
