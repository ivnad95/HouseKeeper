import Foundation
import Testing
@testable import HousekeepingCore

/// Builds entries as GitHub's releases API returns them.
enum GitHubEntry {
    static let base = "https://github.com/ivnad95/HouseKeeper/releases"
    static let digest = "sha256:97df505d3394faea4c33c95e5c47b8c323b8ebf69188fcc3557f361673099e20"

    static func asset(tag: String, name: String = "Housekeeper.dmg", digest: Any = digest, state: String = "uploaded",
                      size: Any = 23_030_134, url: String? = nil) -> [String: Any] {
        ["name": name, "digest": digest, "state": state, "size": size,
         "browser_download_url": url ?? "\(base)/download/\(tag)/\(name)"]
    }

    static func make(_ tag: String, title: Any = "Housekeeper Free", draft: Bool = false, prerelease: Bool = false,
                     published: Any = "2026-12-22T17:34:43Z", body: Any = "UNTRUSTED https://example.org",
                     target: String = "29e968d1f5376c4c8ca63e109a800c68ee57fe6c",
                     assets: [[String: Any]]? = nil) -> [String: Any] {
        ["name": title, "tag_name": tag, "target_commitish": target, "draft": draft, "prerelease": prerelease,
         "published_at": published, "body": body, "assets": assets ?? [asset(tag: tag)]]
    }

    static func data(_ entries: [Any]) throws -> Data { try JSONSerialization.data(withJSONObject: entries) }

    static func releases(_ entries: [Any]) throws -> [ReleaseInfo] {
        try FreeGitHubReleaseFeed.parse(data(entries)).releases
    }
}

@Suite("Public HouseKeeper Free releases")
struct FreeGitHubReleaseFeedTests {
    static let tag = "free-0.1.0-build-172"
    static let sonoma = SystemVersion(14, 6)

    // MARK: Parsing

    @Test func readsVersionAndBuildFromTheTag() throws {
        let item = try #require(try GitHubEntry.releases([GitHubEntry.make(Self.tag)]).first)
        #expect(item.version == "0.1.0" && item.build == "172" && item.minimumSystem == "14.0")
        #expect(item.published == ReleaseFeed.date("2026-12-22T17:34:43Z"))
        #expect(item.downloadURL.absoluteString == "\(GitHubEntry.base)/tag/\(Self.tag)")
        #expect(FreeGitHubReleaseFeed.permitsDetailsURL(item.downloadURL))
        #expect(!item.notes.contains("UNTRUSTED"))
    }

    @Test func titleAndTargetNeverHideOrRenameARelease() throws {
        let titles: [Any] = ["Housekeeper Free 0.1.0 (build 172)", "HouseKeeper Free 0.1.0 (build 172)", "", NSNull(),
                             "Housekeeper Free 9.9.9 (build 999)", 7]
        for title in titles {
            let item = try GitHubEntry.releases([GitHubEntry.make(Self.tag, title: title)]).first
            #expect(item?.version == "0.1.0" && item?.build == "172", "title \(title)")
        }
        #expect(try GitHubEntry.releases([GitHubEntry.make(Self.tag, target: "main")]).count == 1)
    }

    @Test(arguments: [
        "v0.2.308", "pro-0.2.308-build-1028", "free-preview-8666af4", "free-0.1-build-172", "free-0.1.0.1-build-172",
        "free-0.1.0-build-0", "free-0.1.0-build-", "free-0.1.0-build-0172", "free-0.01.0-build-172", "free-0.1.0",
        "free-0.1.0-build-172 ", "free-0.1.0-build-172\n", "Free-0.1.0-build-172", "xfree-0.1.0-build-172",
        "free-0.1.0-build-172-rc1", "free-0.1.0-beta-build-172", "free-0.1.0-build-99999999999999999999",
        "free-0.1.0-build-١٧٢", "free-0.1.0-build-172/../../evil", "",
    ])
    func ignoresOtherEditionsAndMalformedTags(_ tag: String) throws {
        #expect(try GitHubEntry.releases([GitHubEntry.make(tag)]).isEmpty)
    }

    @Test func ignoresDraftsPrereleasesAndUnpublishedReleases() throws {
        #expect(try GitHubEntry.releases([
            GitHubEntry.make(Self.tag, draft: true), GitHubEntry.make(Self.tag, prerelease: true),
            GitHubEntry.make(Self.tag, published: NSNull()), GitHubEntry.make(Self.tag, published: "not-a-date"),
        ]).isEmpty)
    }

    @Test func needsExactlyOneCompleteInstallerForThatTag() throws {
        let tag = Self.tag, hex = String(repeating: "a", count: 64)
        let bad: [[[String: Any]]] = [
            [],
            [GitHubEntry.asset(tag: tag, name: "Housekeeper-Pro.dmg")],
            [GitHubEntry.asset(tag: tag, name: "housekeeper.dmg")],
            [GitHubEntry.asset(tag: tag, state: "starter")],
            [GitHubEntry.asset(tag: tag, size: 0)],
            [GitHubEntry.asset(tag: tag, digest: NSNull())],
            [GitHubEntry.asset(tag: tag, digest: "sha256:bad")],
            [GitHubEntry.asset(tag: tag, digest: "sha512:" + hex)],
            [GitHubEntry.asset(tag: tag, digest: "sha256:" + hex + "\n")],
            [GitHubEntry.asset(tag: tag, url: "https://example.org/Housekeeper.dmg")],
            [GitHubEntry.asset(tag: tag, url: "http://github.com/ivnad95/HouseKeeper/releases/download/\(tag)/Housekeeper.dmg")],
            [GitHubEntry.asset(tag: tag, url: "\(GitHubEntry.base)/download/free-0.1.0-build-149/Housekeeper.dmg")],
            [GitHubEntry.asset(tag: tag, url: "https://github.com/ivnad95/HK/releases/download/\(tag)/Housekeeper.dmg")],
            [GitHubEntry.asset(tag: tag), GitHubEntry.asset(tag: tag)],
        ]
        for assets in bad { #expect(try GitHubEntry.releases([GitHubEntry.make(tag, assets: assets)]).isEmpty, "\(assets)") }
        // Other files next to the installer, even a malformed one, don't matter.
        let extras = [GitHubEntry.asset(tag: tag, name: "Housekeeper.dmg.sha256"), ["name": 5], GitHubEntry.asset(tag: tag)]
        #expect(try GitHubEntry.releases([GitHubEntry.make(tag, assets: extras)]).count == 1)
    }

    @Test func aMalformedReleaseDoesNotHideAValidOne() throws {
        let page = try FreeGitHubReleaseFeed.parse(GitHubEntry.data([
            ["tag_name": 5], "text", NSNull(), [String: Any](), GitHubEntry.make("free-0.1.0-build-171", assets: [["size": "x"]]),
            GitHubEntry.make(Self.tag),
        ] as [Any]))
        #expect(page.releases.map(\.build) == ["172"])
        #expect(page.entryCount == 6)
    }

    @Test func refusesAnswersThatAreNotAReleaseList() {
        for text in ["", "<html>", "{\"message\": \"Not Found\"}", "[{", "null"] {
            #expect(throws: ReleaseFeedError.unreadableList) { try FreeGitHubReleaseFeed.parse(Data(text.utf8)) }
        }
        #expect(throws: ReleaseFeedError.tooLarge) {
            try FreeGitHubReleaseFeed.parse(Data(repeating: 0x20, count: FreeGitHubReleaseFeed.responseLimit + 1))
        }
    }

    // MARK: Required macOS

    @Test(arguments: [
        ("", "14.0"), ("Fixes a problem on macOS 26 or later.", "14.0"), ("For macOS 14 or later, Apple silicon and Intel.", "14.0"),
        ("Notes\r\nMinimum macOS: 15.0\r\nMore", "15.0"), ("- **Minimum macOS:** 15.2 or later", "15.2"),
        ("minimum macos version: macOS 26", "26"), ("Minimum macOS: 13.0", "14.0"),
        ("Minimum macOS: 15.0\nMinimum macOS: 26.0\nMinimum macOS: 15.1", "26.0"),
        ("Minimum macOS: Tahoe", nil), ("Minimum macOS:", nil),
    ] as [(String, String?)])
    func requiredSystemComesFromItsOwnLine(_ body: String, _ expected: String?) {
        #expect(FreeGitHubReleaseFeed.minimumSystem(statedIn: body) == expected)
    }

    @Test func offersTheNewestReleaseThisMacCanRun() throws {
        let releases = try GitHubEntry.releases([
            GitHubEntry.make("free-0.3.0-build-300", body: "Minimum macOS: 15.0"), GitHubEntry.make("free-0.2.0-build-200"),
        ])
        let old = InstalledVersion(version: "0.1.0", build: "172"), middle = InstalledVersion(version: "0.2.0", build: "200")
        func choose(_ installed: InstalledVersion, _ system: SystemVersion) -> ReleaseVerdict? {
            FreeGitHubReleaseFeed.choose(from: releases, installed: installed, system: system)
        }
        #expect(choose(old, Self.sonoma) == .available(releases[1]))
        #expect(choose(old, SystemVersion(15)) == .available(releases[0]))
        #expect(choose(middle, Self.sonoma) == .needsNewerSystem(releases[0], required: "15.0"))
    }
}
