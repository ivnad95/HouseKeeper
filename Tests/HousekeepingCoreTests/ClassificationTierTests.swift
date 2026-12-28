import Foundation
import Testing
@testable import HousekeepingCore

@Suite("Cleaning tier classification")
struct ClassificationTierTests {
  private func item(
    category: String = "userCaches",
    risk: Risk = .safe,
    canTrash: Bool = true,
    path: String = "/Users/me/Library/Caches/x"
  ) -> ScanItem {
    let url = URL(fileURLWithPath: path)
    return ScanItem(
      url: url,
      allowedRoot: url.deletingLastPathComponent(),
      allocatedSize: 1_000,
      logicalSize: 1_000,
      category: category,
      risk: risk,
      isDirectory: true,
      canTrash: canTrash
    )
  }

  @Test func recommendedForSafeActionableCaches() {
    #expect(CleaningTierClassifier.tier(for: item()) == .recommended)
  }

  @Test func reviewWhenMarkedReview() {
    #expect(CleaningTierClassifier.tier(for: item(risk: .review)) == .reviewRequired)
  }

  @Test func protectedWhenNotTrashable() {
    #expect(CleaningTierClassifier.tier(for: item(canTrash: false)) == .protected)
  }

  @Test func advancedForSensitiveCategories() {
    #expect(CleaningTierClassifier.tier(for: item(category: CleanupCatalog.iosBackups.id)) == .advanced)
    #expect(CleaningTierClassifier.tier(for: item(category: CleanupCatalog.aiModels.id)) == .advanced)
  }

  @Test func reviewWhenWorkInProgress() {
    let work = WorkSignals(workplaces: [.init(path: "/Users/me/Dev/App", reason: "Open in Cursor")])
    let subject = item(path: "/Users/me/Dev/App/.next/cache")
    #expect(CleaningTierClassifier.tier(for: subject, work: work) == .reviewRequired)
  }

  @Test func measuredCategoryFractionTracksPartialResults() {
    var measuring = CategoryResult(info: CleanupCatalog.userCaches)
    measuring.isMeasuring = true
    let done = CategoryResult(info: CleanupCatalog.userLogs)
    let result = ModuleResult(module: .cleanup, categories: [measuring, done], startedAt: Date(), finishedAt: Date())
    #expect(result.measuredCategoryFraction == 0.5)
    #expect(result.isPartial == true)
  }
}
extension ClassificationTierTests {
  @Test func everyCleanupCategoryRespectsProtectionAndReview() throws {
    let f = try SafetyFixture()
    let path = f.fx.resolve("~/Developer/App/cache").path
    for info in CleanupCatalog.all {
      let category = info.id

      for risk in [Risk.safe, .review] {
        let blocked = item(category: category, risk: risk, canTrash: false, path: path)
        #expect(CleaningTierClassifier.tier(for: blocked) == .protected)
        #expect(CleaningTierClassifier.tier(for: blocked, activity: "Open in Xcode") == .protected)

        let subject = item(category: category, risk: risk, path: path)
        #expect(CleaningTierClassifier.tier(for: subject, categoryActionable: false) == .protected)
        #expect(CleaningTierClassifier.tier(for: subject, activity: "Open in Xcode") == .reviewRequired)

        var openOwner = subject
        openOwner.quitOwnerFirst = true
        #expect(CleaningTierClassifier.tier(for: openOwner) == .reviewRequired)

        let tier = CleaningTierClassifier.tier(for: subject, categoryActionable: info.actionable)
        if !info.actionable {
          #expect(tier == .protected)
        } else if CleaningTierCatalog.advancedCategories.contains(category) {
          #expect(tier == .advanced)
        } else {
          #expect(tier == (risk == .safe ? .recommended : .reviewRequired))
        }
      }
    }
  }

  @Test func tierIdentifiersAndLabelsAreStable() throws {
    let expected: [(CleaningTier, String, String)] = [
      (.recommended, "recommended", "Recommended"),
      (.reviewRequired, "reviewRequired", "Review required"),
      (.advanced, "advanced", "Advanced"),
      (.protected, "protected", "Protected"),
    ]
    #expect(CleaningTier.allCases == expected.map(\.0))
    for (tier, id, title) in expected {
      let encoded = try JSONEncoder().encode(tier)
      #expect(String(decoding: encoded, as: UTF8.self) == "\"\(id)\"")
      #expect(try JSONDecoder().decode(CleaningTier.self, from: encoded) == tier)
      #expect(tier.title == title)
    }
    let known = Set(CleanupCatalog.all.map(\.id))
    #expect(CleaningTierCatalog.advancedCategories.isSubset(of: known))
  }

  @Test func scannedFixturesReceiveExpectedTiers() async throws {
    let f = try SafetyFixture()
    let fx = f.fx
    try fx.file("~/Library/Caches/com.example.app/data.bin", bytes: 8_000)
    try fx.file("~/Library/Caches/com.apple.Safari/data.bin", bytes: 8_000)
    try fx.file("~/Library/Caches/app.housekeeping.mac/data.bin", bytes: 8_000)
    try fx.file("~/.ollama/models/blobs/model", bytes: 8_000)
    try fx.file("/Library/Caches/system/data.bin", bytes: 8_000)
    try CleanupProjectTests.node(fx, "~/Developer/idle")
    try CleanupProjectTests.ageTree(fx, "~/Developer/idle", days: 90)

    let result = await f.scanner().scan()
    let expected: [(String, CleaningTier)] = [
      ("~/Library/Caches/com.example.app", .recommended),
      ("~/Library/Caches/com.apple.Safari", .reviewRequired),
      ("~/Library/Caches/app.housekeeping.mac", .protected),
      ("~/.ollama/models", .advanced),
      ("/Library/Caches/system", .protected),
      ("~/Developer/idle/node_modules", .advanced),
    ]
    for (path, tier) in expected {
      let found = try #require(result.allItems.first { $0.url.path == fx.resolve(path).path }, "\(path)")
      let category = try #require(result.categories.first { $0.id == found.category })
      #expect(CleaningTierClassifier.tier(for: found, categoryActionable: category.info.actionable) == tier,
              "\(path)")
    }
  }

  @Test func workSignalsAffectOnlyTheMatchingProject() throws {
    let f = try SafetyFixture()
    let project = try f.fx.dir("~/Developer/App")
    let sibling = try f.fx.dir("~/Developer/App-copy")
    let work = WorkSignals(workplaces: [.init(path: project.path, reason: "Open in Cursor")])

    let inside = item(category: CleanupCatalog.projectDependencies.id,
                      path: project.appendingPathComponent("node_modules").path)
    let outside = item(category: CleanupCatalog.projectDependencies.id,
                       path: sibling.appendingPathComponent("node_modules").path)
    #expect(CleaningTierClassifier.tier(for: inside, work: work) == .reviewRequired)
    #expect(CleaningTierClassifier.tier(for: outside, work: work) == .advanced)
    #expect(CleaningTierClassifier.tier(for: inside, work: work, categoryActionable: false) == .protected)
  }

  @Test func smartCarePreservesProtectedAndReviewTiers() throws {
    let f = try SafetyFixture()
    let safe = item(path: f.fx.resolve("~/Library/Caches/safe").path)
    let review = item(risk: .review, path: f.fx.resolve("~/Library/Caches/review").path)
    let blocked = item(canTrash: false, path: f.fx.resolve("~/Library/Caches/blocked").path)
    let part = SmartCarePartResult(categories: [
      CategoryResult(info: CleanupCatalog.userCaches, items: [safe, review, blocked]),
    ])
    let combined = SmartCareCombiner.combine([.cleanup: part], startedAt: Date(), finishedAt: Date()).result
    try #require(combined.allItems.count == 3)
    for original in [safe, review, blocked] {
      let copy = try #require(combined.allItems.first { $0.url == original.url })
      #expect(CleaningTierClassifier.tier(for: copy) == CleaningTierClassifier.tier(for: original))
    }
  }

  @Test func smartCarePreservesAdvancedTiers() throws {
    let f = try SafetyFixture()
    let model = item(category: CleanupCatalog.aiModels.id, risk: .review,
                     path: f.fx.resolve("~/.ollama/models").path)
    let part = SmartCarePartResult(categories: [
      CategoryResult(info: CleanupCatalog.aiModels, items: [model]),
    ])
    let combined = SmartCareCombiner.combine([.cleanup: part], startedAt: Date(), finishedAt: Date()).result
    let copy = try #require(combined.allItems.first)
    #expect(CleaningTierClassifier.tier(for: model) == .advanced)
    withKnownIssue("Smart Care prefixes category IDs, which CleaningTierClassifier does not recognise") {
      #expect(CleaningTierClassifier.tier(for: copy) == .advanced)
    }
  }

  @Test func activeProjectMakesItsXcodeBuildDataRequireReview() async throws {
    let f = try SafetyFixture()
    let fx = f.fx
    let project = try fx.dir("~/Developer/Active")
    let derived = "~/Library/Developer/Xcode/DerivedData/Active-abcdefghijkl"
    try fx.file("\(derived)/Build/app.o", bytes: 9_000)
    _ = try fx.plist("\(derived)/info.plist", ["WorkspacePath": project.path])
    try CleanupProjectTests.ageTree(fx, derived, days: 90)

    let work = WorkSignals(workplaces: [.init(path: project.path, reason: "Open in Xcode")])
    let result = await f.scanner(options: CleanupOptions(work: work),
                                 only: [CleanupCatalog.xcodeBuildData]).scan()
    let found = try #require(result.allItems.first)
    #expect(found.project == project.path)
    #expect(!found.selected)
    #expect(CleaningTierClassifier.tier(for: found, activity: work.activity(for: project.path)) == .reviewRequired)

    // Even a build-data item whose stored risk is safe must be reclassified when work starts later.
    var earlier = found
    earlier.risk = .review
    earlier.quitOwnerFirst = false
    #expect(WorkInProgress.heldBack([earlier], signals: work).count == 1)

    var safeEarlier = ScanItem(url: found.url, allowedRoot: found.allowedRoot,
                               allocatedSize: found.allocatedSize, logicalSize: found.logicalSize,
                               category: found.category, risk: .safe, isDirectory: true, canTrash: true)
    safeEarlier.project = project.path
    withKnownIssue("CleaningTierClassifier checks the build-data path instead of the project it belongs to") {
      #expect(CleaningTierClassifier.tier(for: safeEarlier, work: work) == .reviewRequired)
    }
  }
}
