import Foundation
import Testing

@testable import Releases

private func release(_ version: String, pre: Bool = false, draft: Bool = false, zip: Bool = true, body: String = "") -> [String:
    Any]
{
    [
        "tag_name": "v\(version)", "prerelease": pre, "draft": draft, "body": body,
        "html_url": "https://github.com/r/v\(version)",
        "assets": zip ? [["name": "blinkengraphs-\(version)-mac.zip"]] : [],
    ]
}

private func pick(_ releases: [[String: Any]], current: String, prereleases: Bool = false) throws -> Offer? {
    try Offer.pick(JSONSerialization.data(withJSONObject: releases), current: current, prereleases: prereleases)
}

@Test func versionsRankAsReleased() throws {
    let order = ["1.6.0-prerelease.9", "1.6.0-prerelease.10", "1.6.0", "1.10.0"]
    let versions = try order.map { try #require(Version($0)) }
    #expect(versions == versions.shuffled().sorted())
    #expect(Version("1.6") == nil)
    #expect(Version("unknown") == nil)
    #expect(Version("1.6.0-beta.1") == nil)
}

@Test func offersTheNewestReleaseWithEveryChangeSince() throws {
    let list = [
        release("1.6.1-prerelease.60", pre: true), release("1.5.0"), release("1.6.0"), release("1.4.0"),
    ]
    let offer = try #require(try pick(list, current: "1.4.0"))
    #expect(offer.version == "1.6.0")
    #expect(offer.page.absoluteString == "https://github.com/r/v1.6.0")
    #expect(offer.notes.map(\.version) == ["1.6.0", "1.5.0"])
}

@Test func aPrereleaseOnlyWhenOptedInAndWithoutTheOnesBeforeIt() throws {
    let list = [
        release("1.6.1-prerelease.61", pre: true), release("1.6.1-prerelease.60", pre: true), release("1.6.0"),
    ]
    #expect(try pick(list, current: "1.6.0") == nil)
    let offer = try #require(try pick(list, current: "1.5.0", prereleases: true))
    #expect(offer.notes.map(\.version) == ["1.6.1-prerelease.61", "1.6.0"])
}

@Test func skipsDraftsAndReleasesWithoutAZip() throws {
    #expect(try pick([release("2.0.0", draft: true), release("1.9.0", zip: false)], current: "1.6.0") == nil)
}

@Test func anythingButTheListThrows() {
    #expect(throws: (any Error).self) {
        try Offer.pick(Data(#"{"message":"rate limited"}"#.utf8), current: "1.0.0", prereleases: false)
    }
}

@Test func aBodyKeepsItsChangesAndDropsLinksScopesAndScreenshots() {
    let body =
        "## [1.6.0](https://x) (2026-12-22)\r\n\r\n### ⚠ BREAKING CHANGES\r\n\r\n* the `strip` key is gone\r\n\r\n### Features\r\n\r\n"
        + "* a graph under each Hop ([#1](https://x)) ([c81](https://x))\r\n"
        + "* **panel:** the [Panel](https://x) is the only window ([#44](https://x)), closes [#9](https://x)\r\n\r\n"
        + "<!-- screenshots -->\r\n## Screenshots\r\n\r\n### Panel\r\n\r\n<table>\r\n"
    #expect(
        Notes(version: "1.6.0", body: body).groups == [
            .init(title: "Breaking changes", items: ["The strip key is gone"]),
            .init(title: "Features", items: ["A graph under each Hop", "The Panel is the only window"]),
        ])
}

@Test func aPrereleaseDropsItsInstallHelp() {
    let body = "## Changes since [v1.5.0](https://x)\n\n### Bug Fixes\n\n* it fits ([#1](https://x))\n\n## Install\n\n* Unzip\n"
    #expect(Notes(version: "1", body: body).groups == [.init(title: "Bug Fixes", items: ["It fits"])])
    #expect(Notes(version: "1", body: "Nothing user-facing yet.").groups.isEmpty)
}

@Test func anEndlessItemIsReadOnlySoFar() throws {
    let start = ContinuousClock.now
    let notes = Notes(version: "1.0.0", body: "### Features\n* " + String(repeating: "[a](", count: 30_000))
    #expect(try #require(notes.groups.first?.items.first).count <= 1000)
    #expect(ContinuousClock.now - start < .seconds(2))
}
