import Foundation
import Testing
@testable import HousekeepingCore

@Suite("Scan experience")
struct ScanExperienceTests {
    private func result(_ categories: [CategoryResult], cancelled: Bool = false) -> ModuleResult {
        let now = Date()
        return ModuleResult(module: .cleanup, categories: categories, startedAt: now, finishedAt: now, wasCancelled: cancelled)
    }

    @Test func fixtureScanReportsEveryIncludedCategory() async throws {
        let fx = try Fixture(); defer { fx.remove() }
        try CleanupScannerTests.populate(fx)
        let progress = ScanProgress()
        let skipped = Set([CleanupCatalog.iosBackups.id])
        let scanned = await CleanupScanner(roots: fx.roots, pathGuard: PathGuardTests.makeGuard(fx),
                                           skipping: skipped).scan(progress: progress)
        let statuses = progress.categoryStatuses
        #expect(!scanned.wasCancelled)
        #expect(Set(statuses.map(\.id)) == Set(CleanupCatalog.all.map(\.id)).subtracting(skipped))
        #expect(statuses.finishedCategoryCount == statuses.count)
        #expect(progress.partial == nil)
        for category in scanned.categories {
            let status = try #require(statuses.first { $0.id == category.id })
            #expect(status.itemCount == category.items.count)
            #expect(status.bytes == category.totalSize)
            #expect(status.needsPermission == (category.needsPermission != nil))
        }
    }

    @Test func cancelledFixtureScanOffersNoInterruptedItems() async throws {
        let fx = try Fixture(); defer { fx.remove() }
        let file = try fx.file("~/Library/Caches/com.example.app/data.bin", bytes: 50_000)
        let progress = ScanProgress()
        progress.cancel()
        let scanned = await CleanupScanner(roots: fx.roots, pathGuard: PathGuardTests.makeGuard(fx)).scan(progress: progress)
        #expect(scanned.wasCancelled)
        #expect(scanned.categories.allSatisfy { $0.wasInterrupted && $0.items.isEmpty })
        #expect(scanned.completedCategoriesOnly.categories.isEmpty)
        #expect(progress.categoryStatuses.allSatisfy { $0.state == .cancelled && $0.itemCount == 0 })
        #expect(FileManager.default.fileExists(atPath: file.path))
    }

    @Test func cancellationPreservesFinishedCategoryStatus() {
        let progress = ScanProgress()
        progress.beginCategories([CleanupCatalog.userCaches, CleanupCatalog.userLogs, CleanupCatalog.iosBackups])
        #expect(progress.categoryStatuses.allSatisfy { $0.state == .waiting })
        progress.startCategory(CleanupCatalog.userCaches.id)
        progress.finishCategory(CategoryResult(info: CleanupCatalog.userCaches))
        progress.startCategory(CleanupCatalog.userLogs.id)
        progress.cancel()
        #expect(progress.categoryStatuses.map(\.state) == [.finished, .cancelled, .cancelled])
        #expect(progress.categoryStatuses.map(\.label) == ["Nothing found", "Stopped", "Stopped"])
        progress.startCategory(CleanupCatalog.iosBackups.id)
        #expect(progress.categoryStatuses.last?.state == .cancelled)
    }

    @Test func stoppingKeepsDisplayedChangesAndDropsUnfinishedCategories() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let root = try fx.dir("~/Library/Caches")
        let item = SmartCareTest.item(root.appendingPathComponent("cache"), root: root, category: CleanupCatalog.userCaches.id)
        let caches = CategoryResult(info: CleanupCatalog.userCaches, items: [item])
        let logs = CategoryResult(info: CleanupCatalog.userLogs)
        func measuring(_ info: CategoryInfo) -> CategoryResult {
            var category = CategoryResult(info: info)
            category.isMeasuring = true
            return category
        }
        var interrupted = CategoryResult(info: CleanupCatalog.iosBackups, items: [item])
        interrupted.wasInterrupted = true

        // The user already removed the displayed cache item from this partial result.
        let displayed = result([CategoryResult(info: CleanupCatalog.userCaches),
                                measuring(CleanupCatalog.userLogs),
                                measuring(CleanupCatalog.iosBackups),
                                measuring(CleanupCatalog.mailAttachments)])
        let latest = result([caches, logs, interrupted], cancelled: true)
        let stopped = displayed.stopped(keeping: latest)
        #expect(stopped.wasCancelled)
        #expect(!stopped.isPartial)
        #expect(stopped.categories.map(\.id) == [CleanupCatalog.userCaches.id, CleanupCatalog.userLogs.id])
        #expect(stopped.allItems.isEmpty)
        #expect(latest.completedCategoriesOnly.categories.map(\.id) == [CleanupCatalog.userCaches.id, CleanupCatalog.userLogs.id])
    }

    @Test func menuBarKeepsOnlyCompletedCategoriesAfterStopping() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let root = try fx.dir("~/Library/Caches")
        let first = SmartCareTest.item(root.appendingPathComponent("first"), root: root, category: CleanupCatalog.userCaches.id)
        let second = SmartCareTest.item(root.appendingPathComponent("second"), root: root, category: CleanupCatalog.userLogs.id)
        var interrupted = CategoryResult(info: CleanupCatalog.userLogs, items: [second])
        interrupted.wasInterrupted = true
        let scanned = result([CategoryResult(info: CleanupCatalog.userCaches, items: [first]), interrupted], cancelled: true)

        var clean = QuickClean()
        clean.startScan()
        clean.finishCancelledScan(scanned)
        guard case .found(let plan) = clean.phase else {
            Issue.record("Expected completed categories to remain available")
            return
        }
        #expect(plan.items.map(\.id) == [first.id])

        var discarded = QuickClean()
        discarded.startScan()
        discarded.cancelScan()
        discarded.finishCancelledScan(scanned)
        #expect(discarded.phase == .idle)
    }

    @Test func stoppedSystemOverviewDiscardsInterruptedDuplicateSets() async throws {
        let fx = try Fixture(); defer { fx.remove() }
        let root = try fx.dir("~/Downloads")
        let cache = SmartCareTest.item(root.appendingPathComponent("cache"), root: root)
        let duplicate = SmartCareTest.item(root.appendingPathComponent("duplicate"), root: root)
        let completed = SmartCarePartResult(categories: [SmartCareTest.category("completed", [cache])])
        var interrupted = SmartCareTest.category("interrupted", [duplicate])
        interrupted.wasInterrupted = true
        let interruptedCategory = interrupted
        let empty: SmartCareSources.Source = { _, _ in SmartCarePartResult() }
        let progress = ScanProgress()
        let sources = SmartCareSources(
            cleanup: { _, progress in
                progress.cancel()
                return SmartCarePartResult(categories: completed.categories + [interruptedCategory])
            },
            duplicates: { _, progress in
                // Wait until cleanup has cancelled the scan.
                while !progress.isCancelled { try? await Task.sleep(for: .milliseconds(1)) }
                return SmartCarePartResult(categories: [SmartCareTest.category("duplicates", [duplicate])])
            },
            leftovers: empty, privacy: empty, startup: empty)
        let report = await SmartCareOrchestrator(parts: [.cleanup, .duplicates], sources: sources).scan(progress: progress)
        #expect(report.result.wasCancelled)
        #expect(report.result.allItems.map(\.url) == [cache.url])
        #expect(report.summaries.first { $0.part == .duplicates }?.note == "Stopped before this check finished.")
    }
}
