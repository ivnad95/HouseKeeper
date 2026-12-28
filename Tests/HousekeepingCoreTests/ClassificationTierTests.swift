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