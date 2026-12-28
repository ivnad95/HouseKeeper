import Foundation
import ObjectiveC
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
/// Holds the Broken Preferences category while it parses a fixture file, so a test can observe and cancel a scan.
private final class PreferenceReadGate: @unchecked Sendable {
    private typealias Implementation = @convention(c) (
        AnyObject, Selector, NSData, UInt,
        UnsafeMutablePointer<UInt>?,
        AutoreleasingUnsafeMutablePointer<NSError?>?
    ) -> AnyObject?

    private static let lock = NSLock()
    nonisolated(unsafe) private static var gates: [Data: PreferenceReadGate] = [:]
    nonisolated(unsafe) private static var original: Implementation?

    private static let installed: Bool = {
        let selector = NSSelectorFromString("propertyListWithData:options:format:error:")
        guard let method = class_getClassMethod(PropertyListSerialization.self, selector) else { return false }
        let previous = unsafeBitCast(method_getImplementation(method), to: Implementation.self)
        original = previous
        let block: @convention(block) (
            AnyObject, NSData, UInt,
            UnsafeMutablePointer<UInt>?,
            AutoreleasingUnsafeMutablePointer<NSError?>?
        ) -> AnyObject? = { cls, data, options, format, error in
            let gate = lock.withLock { gates[data as Data] }
            if let gate {
                if gate.semaphore.wait(timeout: .now() + 30) == .timedOut {
                    Issue.record("The fixture preference read was not released")
                }
            }
            return previous(cls, selector, data, options, format, error)
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
        return true
    }()

    private let semaphore = DispatchSemaphore(value: 0)
    private let marker: Data
    private var released = false

    init(_ f: SafetyFixture) throws {
        marker = Data("blocked fixture preference \(UUID().uuidString)".utf8)
        try f.fx.file("~/Library/Preferences/com.example.blocked.plist", contents: marker)
        try #require(Self.installed)
        Self.lock.withLock { Self.gates[marker] = self }
    }

    func release() {
        Self.lock.withLock {
            guard !released else { return }
            released = true
            Self.gates[marker] = nil
            semaphore.signal()
        }
    }

    deinit { release() }
}

extension PartialScanCancellationTests {
    private static let categories = [
        CleanupCatalog.userCaches, CleanupCatalog.userLogs, CleanupCatalog.brokenPreferences,
    ]

    private func populate(_ f: SafetyFixture) throws {
        try f.fx.file("~/Library/Caches/com.example.app/data.bin", bytes: 12_000)
        try f.fx.file("~/Library/Logs/Example/run.log", bytes: 8_000)
        try f.fx.file("~/Library/Preferences/com.example.broken.plist", contents: Data("broken".utf8))
    }

    private func waitForPartial(_ progress: ScanProgress) async throws -> ModuleResult {
        let deadline = ContinuousClock.now + .seconds(15)
        while ContinuousClock.now < deadline {
            if let partial = progress.partial?.result {
                let finished = Set(partial.categories.filter { !$0.isMeasuring }.map(\.id))
                if finished.contains(CleanupCatalog.userCaches.id),
                   finished.contains(CleanupCatalog.userLogs.id) {
                    return partial
                }
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("Cleanup did not publish partial results")
        throw CancellationError()
    }

    @Test func cleanupPublishesFinishedCategoriesAndCompletes() async throws {
        let f = try SafetyFixture()
        try populate(f)
        let gate = try PreferenceReadGate(f)
        defer { gate.release() }
        let progress = ScanProgress()
        let scanner = f.scanner(only: Self.categories)
        let task = Task { await scanner.scan(progress: progress, partialAfter: .zero) }

        let partial: ModuleResult
        do {
            partial = try await waitForPartial(progress)
        } catch {
            gate.release()
            _ = await task.value
            throw error
        }
        #expect(partial.module == .cleanup)
        #expect(partial.isPartial)
        #expect(!partial.wasCancelled)
        #expect(partial.categories.map(\.id) == Self.categories.map(\.id))
        let waiting = try #require(partial.categories.first { $0.id == CleanupCatalog.brokenPreferences.id })
        #expect(waiting.isMeasuring && waiting.items.isEmpty)
        #expect(abs(partial.measuredCategoryFraction - 2.0 / 3.0) < 0.0001)

        gate.release()
        let final = await task.value
        #expect(!final.wasCancelled)
        #expect(!final.isPartial)
        #expect(final.measuredCategoryFraction == 1)
        #expect(final.categories.map(\.id) == Self.categories.map(\.id))
        #expect(final.allItems.count == 4)

        for category in partial.categories where !category.isMeasuring {
            let completed = try #require(final.categories.first { $0.id == category.id })
            #expect(completed.items == category.items)
        }
    }

    @Test func cancellingCleanupAfterPartialResultsStopsRemainingWork() async throws {
        let f = try SafetyFixture()
        try populate(f)
        let gate = try PreferenceReadGate(f)
        defer { gate.release() }
        let progress = ScanProgress()
        let scanner = f.scanner(only: Self.categories)
        let task = Task { await scanner.scan(progress: progress, partialAfter: .zero) }

        let partial: ModuleResult
        do {
            partial = try await waitForPartial(progress)
        } catch {
            gate.release()
            _ = await task.value
            throw error
        }

        progress.cancel()
        progress.cancel() // A second Stop is harmless.
        let version = progress.partial?.version
        gate.release()
        let cancelled = await task.value

        #expect(cancelled.wasCancelled)
        #expect(!cancelled.isPartial)
        #expect(cancelled.categories.map(\.id) == Self.categories.map(\.id))
        #expect(progress.partial?.version == version, "No partial result should be published after cancellation")
        #expect(progress.partial?.result.categories.map(\.items) == partial.categories.map(\.items))

        // Categories that had finished keep their complete measurements.
        for category in partial.categories where !category.isMeasuring {
            let retained = try #require(cancelled.categories.first { $0.id == category.id })
            #expect(retained.items == category.items)
        }
        // The category still measuring when Stop arrived must not report unmeasured files.
        let interrupted = try #require(cancelled.categories.first { $0.id == CleanupCatalog.brokenPreferences.id })
        #expect(interrupted.items.isEmpty)

        let merged = partial.filling(from: cancelled)
        #expect(merged.wasCancelled)
        #expect(!merged.isPartial)
        #expect(merged.categories.map(\.items) == cancelled.categories.map(\.items))

        let before = try f.snapshot()
        let fresh = await scanner.scan(progress: ScanProgress())
        #expect(!fresh.wasCancelled)
        #expect(fresh.allItems.count == 4)
        #expect(try f.snapshot() == before)
        #expect(f.service.ledger.all.isEmpty)
    }

    @Test func cleanupCancelledBeforeStartReturnsNoItems() async throws {
        let f = try SafetyFixture()
        try populate(f)
        let before = try f.snapshot()
        let progress = ScanProgress()
        progress.cancel()
        let result = await f.scanner().scan(progress: progress, partialAfter: .zero)
        #expect(result.wasCancelled)
        #expect(!result.allItems.contains { $0.isDirectory })
        #expect(result.allItems.isEmpty)
        #expect(!result.isPartial)
        #expect(Set(result.categories.map(\.id)) == Set(CleanupCatalog.all.map(\.id)))
        #expect(progress.partial == nil)
        #expect(try f.snapshot() == before)
    }

    @Test func quickCleanupDoesNotPublishLatePartialResults() async throws {
        let f = try SafetyFixture()
        try populate(f)
        let progress = ScanProgress()
        let result = await f.scanner(only: Self.categories).scan(progress: progress)
        #expect(!result.wasCancelled && !result.isPartial)
        #expect(result.allItems.count == 3)
        #expect(progress.partial == nil)

        // Deliver every category before the deadline, regardless of how long the scan took.
        let collector = PartialResults(started: result.startedAt, progress: progress, expected: Self.categories)
        for category in result.categories {
            collector.add(category)
            #expect(progress.partial == nil)
        }
        collector.deadlinePassed()
        #expect(progress.partial == nil)

        // If the deadline arrives before the last category, the unfinished category is published.
        let slowProgress = ScanProgress()
        let slow = PartialResults(started: result.startedAt, progress: slowProgress, expected: Self.categories)
        for category in result.categories.dropLast() { slow.add(category) }
        #expect(slowProgress.partial == nil)
        slow.deadlinePassed()
        let partial = try #require(slowProgress.partial)
        #expect(partial.result.categories.map(\.id) == Self.categories.map(\.id))
        #expect(partial.result.categories.last?.isMeasuring == true)

        slow.add(try #require(result.categories.last))
        slow.deadlinePassed()
        #expect(slowProgress.partial?.version == partial.version)
        #expect(slowProgress.partial?.result.categories.map(\.items) == partial.result.categories.map(\.items))
    }

    @Test func fillingPartialResultsDoesNotRestoreItemsAlreadyRemoved() async throws {
        let f = try SafetyFixture()
        try populate(f)
        let full = await f.scanner(only: Self.categories).scan()
        let cache = try #require(full.allItems.first { $0.category == CleanupCatalog.userCaches.id })
        var waiting = CategoryResult(info: CleanupCatalog.brokenPreferences)
        waiting.isMeasuring = true
        let partial = ModuleResult(
            module: .cleanup,
            categories: full.categories.filter { $0.id != CleanupCatalog.brokenPreferences.id } + [waiting],
            startedAt: full.startedAt, finishedAt: full.finishedAt)

        let outcome = f.service.moveToTrash([SafetyFixture.request(cache)], module: .cleanup)
        try #require(outcome.moved.count == 1)
        var displayed = partial
        let index = try #require(displayed.categories.firstIndex { $0.id == CleanupCatalog.userCaches.id })
        displayed.categories[index].items.removeAll { $0.id == cache.id }

        let merged = displayed.filling(from: full)
        #expect(!merged.allItems.contains { $0.id == cache.id })
        #expect(!merged.isPartial)
        #expect(merged.allItems.count == full.allItems.count - 1)
        #expect(f.service.undo(batch: outcome.batch).restored.count == 1)
    }

    @Test func spaceLensCancelledBeforeStartMarksRootUnscanned() throws {
        let f = try SafetyFixture()
        try f.fx.file("~/Scan/a/file.bin", bytes: 40_000)
        let progress = ScanProgress()
        progress.cancel()
        let visited = SafetyRecorder()
        var scanner = SpaceScanner.keepingAll
        scanner.willReadFolder = { visited.add($0) }

        let tree = scanner.scan(f.fx.resolve("~/Scan"), progress: progress)
        #expect(tree.stats.wasStopped)
        #expect(visited.values.isEmpty)
        #expect(tree.root.status == .notScanned)
        #expect(tree.root.size == 0)
        #expect(tree.root.fileCount == 0)
        let policy = SpaceLensPolicy(roots: f.roots, pathGuard: f.service.pathGuard)
        #expect(!policy.isSelectable(SpaceTree.rootID, in: tree))
    }

    @Test func spaceLensCancellationProtectsIncompleteFoldersAndAllowsFreshScan() throws {
        let f = try SafetyFixture()
        let root = try f.fx.dir("~/Scan")
        try f.fx.file("~/Scan/top.bin", bytes: 40_000)
        for name in ["a", "b", "c", "d"] {
            try f.fx.file("~/Scan/\(name)/file.bin", bytes: 40_000)
            try f.fx.file("~/Scan/\(name)/nested/deep.bin", bytes: 60_000)
        }
        let before = try f.snapshot()
        let progress = ScanProgress()
        let visited = SafetyRecorder()
        var scanner = SpaceScanner.keepingAll
        scanner.threadCount = 1
        scanner.willReadFolder = { path in
            visited.add(path)
            if path == root.appendingPathComponent("b/nested").path {
                progress.cancel()
            }
        }

        let partial = scanner.scan(root, progress: progress)
        #expect(partial.stats.wasStopped)
        #expect(visited.values.last == root.appendingPathComponent("b/nested").path)
        #expect(partial.stats.directories == visited.values.count)

        let policy = SpaceLensPolicy(roots: f.roots, pathGuard: f.service.pathGuard)
        var selection = SpaceSelection()
        var incomplete = 0
        for id in partial.ids {
            let node = partial[id]
            if node.status == .notScanned {
                incomplete += 1
                #expect(node.size == 0 && node.fileCount == 0)
                #expect(policy.protection(of: id, in: partial) == .notScanned)
                let selected = selection.toggle(id, in: partial, policy: policy)
                #expect(!selected)
            } else if node.incompleteCount > 0 && id != SpaceTree.rootID {
                #expect(policy.protection(of: id, in: partial) == .incomplete)
                let selected = selection.toggle(id, in: partial, policy: policy)
                #expect(!selected)
            }
        }
        #expect(incomplete > 0)
        #expect(partial.root.size == partial.children(of: SpaceTree.rootID).reduce(0) { $0 + $1.size })

        // A file that was fully read before cancellation remains available.
        let top = try #require(partial.node("top.bin"))
        #expect(policy.isSelectable(top.id, in: partial))

        let full = SpaceScanner.keepingAll.scan(root, progress: ScanProgress())
        #expect(!full.stats.wasStopped)
        #expect(full.root.incompleteCount == 0)
        #expect(full.root.fileCount == 9)
        #expect(partial.root.size < full.root.size)
        #expect(try f.snapshot() == before)
        #expect(f.service.ledger.all.isEmpty)
    }

    @Test func spaceLensFinishingLastFolderIsComplete() throws {
        let f = try SafetyFixture()
        let root = try f.fx.dir("~/Scan")
        try f.fx.file("~/Scan/file.bin", bytes: 40_000)
        let progress = ScanProgress()
        var scanner = SpaceScanner.keepingAll
        scanner.threadCount = 1
        // Stop arrives while the only folder is being read; nothing remains unread afterwards.
        scanner.willReadFolder = { _ in progress.cancel() }
        let tree = scanner.scan(root, progress: progress)
        #expect(tree.root.status == .complete)
        #expect(tree.root.fileCount == 1)
        #expect(tree.root.incompleteCount == 0)
    }
}
