import Foundation
import Testing
@testable import HousekeepingCore

@Suite("Scan steps")
struct ScanStepTests {
    @Test func privacyScanReportsEachCheckWithItsRealCount() async throws {
        let fx = try Fixture(); defer { fx.remove() }
        try ProtectionPermissionsTests.makeDatabases(fx)
        try fx.file("~/Library/Application Support/Firefox/Profiles/x.default/cookies.sqlite", bytes: 10)
        var scanner = ProtectionScanner(roots: fx.roots, runner: RecordingCommandRunner(), wifiSecurities: { _ in nil })
        scanner.reportsSteps = true
        let progress = ScanProgress()
        let report = await scanner.scan(progress: progress)
        let steps = Dictionary(uniqueKeysWithValues: progress.categoryStatuses.map { ($0.id, $0) })
        #expect(steps.count == 4 && steps.values.allSatisfy { $0.state == .finished })
        #expect(steps["browsers"]?.itemCount == report.traces.count)
        #expect(steps["recent"]?.itemCount == report.recentItems.lists.count)
        #expect(steps["wifi"]?.itemCount == report.wifi.networks.count)
        #expect(steps["permissions"]?.itemCount == report.permissions.apps.count)
    }

    @Test func monitorScanReportsEachCheckWithItsRealCount() async throws {
        let fx = try Fixture(); defer { fx.remove() }
        _ = try fx.plist("~/Library/LaunchAgents/com.vendor.a.plist", ["Label": "com.vendor.a", "Program": "/opt/a"])
        var scanner = PerformanceScanner(roots: fx.roots, runner: RecordingCommandRunner())
        scanner.reportsSteps = true
        let progress = ScanProgress()
        _ = await scanner.scan(progress: progress)
        #expect(progress.categoryStatuses.map(\.state) == [.finished, .finished, .finished])
        #expect(progress.categoryStatuses.last?.label == "1 item")
    }

    /// System Overview runs several scanners on one progress; none of them may replace Reclaim's categories.
    @Test func sharedProgressKeepsItsOwnCategories() async throws {
        let fx = try Fixture(); defer { fx.remove() }
        let progress = ScanProgress()
        progress.beginCategories([CleanupCatalog.userCaches])
        _ = await PerformanceScanner(roots: fx.roots, runner: RecordingCommandRunner()).scan(progress: progress)
        _ = await LeftoversScanner(roots: fx.roots, runner: nil).scan(progress: progress)
        #expect(progress.categoryStatuses.map(\.id) == [CleanupCatalog.userCaches.id])
    }

    @Test func aStoppedStepNeverFinishes() {
        let progress = ScanProgress()
        progress.beginSteps(LeftoversScanner.steps)
        progress.startCategory("leftovers")
        progress.cancel()
        progress.finishStep("leftovers", items: 12)
        #expect(progress.categoryStatuses.allSatisfy { $0.state == .cancelled && $0.itemCount == 0 })
        #expect(progress.categoryStatuses.discoveryCount == 0)
    }

    @Test func onlyFinishedCategoriesCountAsFound() {
        let info = CleanupCatalog.userCaches
        var finished = ScanCategoryStatus(info: info, state: .finished)
        finished.bytes = 400
        finished.itemCount = 2
        var running = ScanCategoryStatus(info: CleanupCatalog.userLogs, state: .scanning)
        running.bytes = 900
        running.itemCount = 9
        #expect([finished, running].foundBytes == 400)
        #expect([finished, running].foundItems == 2)
        #expect([finished, running].discoveryCount == 1)
    }

    @Test func atlasScanMeasuresWhatItReads() throws {
        let fx = try Fixture(); defer { fx.remove() }
        try fx.file("~/Movies/clip.mov", bytes: 200_000)
        try fx.file("~/Documents/deep/report.pdf", bytes: 50_000)
        let progress = ScanProgress()
        let tree = SpaceScanner().scan(fx.roots.home, progress: progress)
        #expect(progress.bytesMeasured == tree[SpaceTree.rootID].size)
        #expect(progress.bytesMeasured > 0)
    }
}
