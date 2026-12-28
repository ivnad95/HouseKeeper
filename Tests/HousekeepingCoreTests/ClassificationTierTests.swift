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
    @Test func systemOverviewKeepsAdvancedClassification() {
        let subject = item(category: "cleanup.packageCaches")
        #expect(CleaningTierClassifier.tier(for: subject) == .advanced)
        #expect(CleaningTierClassifier.tier(for: item(category: CleanupCatalog.systemLogs.id)) == .advanced)
    }

    @Test func permissionsLowerTheRecommendation() {
        #expect(CleaningTierClassifier.tier(for: item(), permission: .fullDiskAccess) == .reviewRequired)
        #expect(CleaningTierClassifier.tier(for: item(), permission: .administrator) == .advanced)
        #expect(CleaningTierClassifier.tier(for: item(canTrash: false), permission: .administrator) == .protected)
        #expect(CleaningTierClassifier.tier(for: item(), ambiguous: true) == .reviewRequired)
    }

    @Test func categoryAndOpenOwnerAreRespected() {
        let listed = CategoryResult(info: CleanupCatalog.mailAttachments)
        #expect(CleaningTierClassifier.tier(for: item(), category: listed, work: WorkSignals()) == .protected)
        var open = item()
        open.quitOwnerFirst = true
        #expect(CleaningTierClassifier.tier(for: open) == .reviewRequired)
        let advanced = CategoryResult(info: CleanupCatalog.packageCaches)
        #expect(CleaningTierClassifier.tier(for: item(), category: advanced, work: WorkSignals()) == .advanced)
    }

    @Test func activeProjectRequiresReview() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let cache = try fixture.file("~/Library/Caches/build/data")
        let project = try fixture.dir("~/Developer/Example")
        var subject = ScanItem(url: cache, allowedRoot: cache.deletingLastPathComponent(), allocatedSize: 100,
                               logicalSize: 100, category: "userCaches", risk: .safe, isDirectory: false, canTrash: true)
        subject.project = project.path
        let work = WorkSignals(workplaces: [.init(path: project.path, reason: "Open in Xcode")])
        #expect(CleaningTierClassifier.tier(for: subject, work: work) == .reviewRequired)
    }

    @Test func pathGuardRefusalsAreProtected() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let cache = try fixture.file("~/Library/Caches/example/data")
        let key = try fixture.file("~/Library/Keychains/login")
        let link = try fixture.symlink("~/Library/Caches/example/link", to: key.path)
        let root = fixture.home.appendingPathComponent("Library/Caches")
        let guardrail = PathGuard(roots: fixture.roots)

        func subject(_ url: URL, root: URL) -> ScanItem {
            ScanItem(url: url, allowedRoot: root, allocatedSize: 100, logicalSize: 100,
                     category: "userCaches", risk: .safe, isDirectory: false, canTrash: true)
        }
        #expect(CleaningTierClassifier.validatedTier(for: subject(cache, root: root), pathGuard: guardrail) == .recommended)
        #expect(CleaningTierClassifier.validatedTier(for: subject(link, root: root), pathGuard: guardrail) == .protected)
        #expect(CleaningTierClassifier.validatedTier(
            for: subject(key, root: key.deletingLastPathComponent()), pathGuard: guardrail) == .protected)
        let missing = root.appendingPathComponent("missing")
        #expect(CleaningTierClassifier.validatedTier(for: subject(missing, root: root), pathGuard: guardrail) == .protected)
        #expect(FileManager.default.fileExists(atPath: cache.path))
        #expect(FileManager.default.fileExists(atPath: key.path))
    }
}
