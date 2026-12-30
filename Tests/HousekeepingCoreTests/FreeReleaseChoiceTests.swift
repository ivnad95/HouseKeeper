import Foundation
import Testing
@testable import HousekeepingCore

@Suite("Choosing a HouseKeeper Free release")
struct FreeReleaseChoiceTests {
    private func choose(_ tags: [String], version: String, build: String?) throws -> ReleaseVerdict? {
        try FreeGitHubReleaseFeed.choose(from: GitHubEntry.releases(tags.map { GitHubEntry.make($0) }),
                                         installed: .init(version: version, build: build), system: SystemVersion(14, 6))
    }

    @Test(arguments: [
        ("0.1.0", "149", true),   // same version, older build
        ("0.1.0", "172", false),  // identical
        ("0.1.0", "173", false),  // same version, newer build
        ("0.0.9", "999", true),   // older version with a higher build
        ("0.2.0", "1", false),    // newer version with a lower build
        ("0.2.307", "1010", false), // a Pro build
    ])
    func comparesVersionThenBuild(_ version: String, _ build: String, _ offered: Bool) throws {
        let verdict = try #require(try choose(["free-0.1.0-build-172"], version: version, build: build))
        if offered {
            #expect(verdict == .available(verdict.release))
        } else {
            #expect(verdict == .upToDate(latest: verdict.release))
        }
    }

    @Test func comparesNumbersNotText() throws {
        let tags = ["free-0.9.0-build-900", "free-0.10.0-build-20", "free-0.10.0-build-100", "free-0.10.0-build-99"]
        for order in [tags, tags.reversed()] {
            let release = try #require(try choose(order, version: "0.9.0", build: "900")).release
            #expect(release.version == "0.10.0" && release.build == "100")
        }
    }

    @Test func noReleaseMeansNoVerdict() throws {
        #expect(try choose([], version: "0.1.0", build: "1") == nil)
        #expect(try choose(["v0.2.308", "pro-0.2.308-build-1028"], version: "0.1.0", build: "1") == nil)
    }

    @Test(arguments: [("0.1.0", nil), ("0.1.0", "abc"), ("0.1.0", "0"), ("dev", "5")] as [(String, String?)])
    func copiesWithoutUsableNumbersAreNotCompared(_ version: String, _ build: String?) {
        #expect(!FreeGitHubReleaseFeed.canCompare(.init(version: version, build: build)))
    }

    // MARK: Cached records and links

    @Test func judgesCachedRecordsAndDiscardsForeignOnes() throws {
        func cached(_ version: String, _ build: String?, _ url: String) -> ReleaseVerdict? {
            FreeGitHubReleaseFeed.judge(ReleaseInfo(version: version, build: build, minimumSystem: "14.0", downloadURL: URL(string: url)!),
                                        installed: .init(version: "0.1.0", build: "149"), system: SystemVersion(14))
        }
        let page = "\(GitHubEntry.base)/tag/free-0.1.0-build-172"
        #expect(cached("0.1.0", "172", page).map { $0 == .available($0.release) } == true)
        #expect(cached("0.1.0", "111", "https://github.com/ivnad95/HK/releases/tag/free-preview-4214ea5") == nil)
        #expect(cached("9.0.0", "172", page) == nil)
        #expect(cached("0.1.0", "999", page) == nil)
        #expect(cached("0.1.0", nil, page) == nil)
    }

    /// The exact file an older build wrote: it loads without an error, and is then not used.
    @Test func recordFromAnOlderBuildLoadsAndIsDiscarded() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let old = ReleaseInfo(version: "0.1.0", build: "111", minimumSystem: "14.0", published: Date(timeIntervalSince1970: 1_796_663_791),
                              notes: "Universal preview for Apple silicon and Intel. It is not notarised.",
                              downloadURL: URL(string: "https://github.com/ivnad95/HK/releases/tag/free-preview-4214ea5")!)
        let file = fixture.roots.appData.appendingPathComponent("free-update-check-v1.json")
        ReleaseCheckStore(fileURL: file).save(.init(checkedAt: Date(timeIntervalSince1970: 1_796_700_000), latest: old))
        let store = ReleaseCheckStore(fileURL: file)
        let record = try #require(store.record)
        #expect(store.lastError == nil)
        #expect(FreeGitHubReleaseFeed.judge(record.latest, installed: .init(version: "0.1.0", build: "96"), system: SystemVersion(14)) == nil)
    }

    @Test(arguments: [
        "https://example.org/ivnad95/HouseKeeper/releases/tag/free-0.1.0-build-172",
        "http://github.com/ivnad95/HouseKeeper/releases/tag/free-0.1.0-build-172",
        "https://github.com/other/HouseKeeper/releases/tag/free-0.1.0-build-172",
        "https://github.com/ivnad95/HK/releases/tag/free-0.1.0-build-172",
        "https://github.com/ivnad95/housekeeper/releases/tag/free-0.1.0-build-172",
        "https://github.com/ivnad95/HouseKeeper/releases/tag/free-preview-8666af4",
        "https://github.com/ivnad95/HouseKeeper/releases/tag/v0.2.308",
        "https://github.com/ivnad95/HouseKeeper/releases/download/free-0.1.0-build-172/Housekeeper.dmg",
        "https://github.com/ivnad95/HouseKeeper/releases/tag/free-0.1.0-build-172?redirect=evil",
        "https://github.com/ivnad95/HouseKeeper/releases/tag/free-0.1.0-build-172#x",
        "https://github.com/ivnad95/HouseKeeper/releases/tag/free-0.1.0-build-172/",
    ])
    func opensOnlyCanonicalReleasePages(_ link: String) {
        #expect(!FreeGitHubReleaseFeed.permitsDetailsURL(URL(string: link)!))
    }

    // MARK: Notifications

    private func release(_ version: String, _ build: String) -> ReleaseInfo {
        ReleaseInfo(version: version, build: build, downloadURL: URL(string: GitHubEntry.base)!)
    }

    @Test func announcesEachVersionAndBuildOnce() {
        let last = ReleaseNotice(version: "0.1.0", build: "172")
        #expect(ReleaseNotice.isDue(for: release("0.1.0", "172"), after: nil))
        #expect(!ReleaseNotice.isDue(for: release("0.1.0", "172"), after: last))
        #expect(ReleaseNotice.isDue(for: release("0.1.0", "173"), after: last))
        #expect(ReleaseNotice.isDue(for: release("0.2.0", "20"), after: last)) // newer version, lower build
        #expect(!ReleaseNotice.isDue(for: release("0.1.0", "149"), after: last))
    }

    @Test func remembersTheLastNoticeAndReadsTheOldFormat() throws {
        let name = "hk-notice-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(ReleaseNotice.last(in: defaults) == nil)
        defaults.set(111, forKey: ReleaseNotice.legacyKey)
        #expect(ReleaseNotice.last(in: defaults) == ReleaseNotice(version: "0.1.0", build: "111"))
        ReleaseNotice(release("0.2.0", "20")).save(in: defaults)
        #expect(ReleaseNotice.last(in: defaults) == ReleaseNotice(version: "0.2.0", build: "20"))
        defaults.set("garbage", forKey: ReleaseNotice.key)
        #expect(ReleaseNotice.last(in: defaults) == ReleaseNotice(version: "0.1.0", build: "111"))
    }
}
