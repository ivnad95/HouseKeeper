import Foundation
import Testing
@testable import HousekeepingCore

@Suite("Partial scan cancellation")
struct PartialScanCancellationTests {
  @Test func cancelBeforeFinishMarksCancelled() async {
    let progress = ScanProgress()
    progress.cancel()
    let scanner = CleanupScanner(roots: Roots.system, skipping: Set(CleanupCatalog.all.map(\.id)))
    let result = await scanner.scan(progress: progress)
    #expect(result.wasCancelled == true)
  }

  @Test func partialPublishesMeasuringPlaceholders() async {
    let progress = ScanProgress()
    let started = Date()
    var measuring = CategoryResult(info: CleanupCatalog.userCaches)
    measuring.isMeasuring = true
    let partial = ModuleResult(
      module: .cleanup,
      categories: [measuring, CategoryResult(info: CleanupCatalog.userLogs)],
      startedAt: started,
      finishedAt: started
    )
    progress.publish(partial: partial)
    let snapshot = progress.partial?.result
    #expect(snapshot?.isPartial == true)
    #expect(snapshot?.measuredCategoryFraction == 0.5)
  }
}