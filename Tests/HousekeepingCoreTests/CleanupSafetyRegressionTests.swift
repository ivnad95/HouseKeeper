import Darwin
import Foundation
import ObjectiveC
import Testing
@testable import HousekeepingCore

@Suite("Cleanup safety regressions")
struct CleanupSafetyRegressionTests {
    private func scanner(_ fx: Fixture, only: [CategoryInfo]? = nil) -> CleanupScanner {
        let roots = Roots.fromEnvironment(["HK_ROOT": fx.root.path])
        let skipping = only.map { selected in
            Set(CleanupCatalog.all.map(\.id)).subtracting(selected.map(\.id))
        } ?? []
        return CleanupScanner(roots: roots, pathGuard: PathGuardTests.makeGuard(fx), skipping: skipping)
    }

    @Test func nestedPhotosLibrariesAreProtectedDuringCleanupScans() async throws {
        let fx = try Fixture(); defer { fx.remove() }
        let photo = try fx.file("~/Library/Caches/photo-holder/Archive.photoslibrary/database", bytes: 9_000)
        let deep = try fx.file("~/Library/Logs/deep/a/b/Family.PHOTOSLIBRARY/database", bytes: 9_000)
        let safe = try fx.file("~/Library/Caches/safe/data.bin", bytes: 9_000)
        try fx.file("~/Library/Caches/similar/Archive.photoslibrary.bak", bytes: 9_000)
        let outside = try fx.dir("~/Pictures/Outside.photoslibrary")
        try fx.file("~/Library/Caches/linked/data.bin", bytes: 9_000)
        try fx.symlink("~/Library/Caches/linked/link", to: outside.path)

        let result = await scanner(fx, only: [CleanupCatalog.userCaches, CleanupCatalog.userLogs]).scan()
        let combined = SmartCareCombiner.combine([.cleanup: SmartCarePartResult(categories: result.categories)],
                                                 startedAt: Date(), finishedAt: Date()).result
        for file in [photo, deep] {
            let relative = file.path.replacingOccurrences(of: fx.home.path + "/", with: "")
            let parts = relative.split(separator: "/")
            let holder = fx.home.appendingPathComponent(parts.prefix(3).joined(separator: "/")).path
            for scanned in [result, combined] {
                let item = try #require(scanned.allItems.first { $0.url.path == holder }, "\(holder)")
                #expect(!item.canTrash)
                #expect(!item.selected)
                #expect(item.cleaningTier == .protected)
                #expect(item.detail == "Contains a Photos library. Manage it in Photos.")
                #expect(!scanned.preselectedIDs.contains(item.id))
            }
            #expect(throws: PathGuardError.self) {
                try PathGuardTests.makeGuard(fx).validate(URL(fileURLWithPath: holder),
                                                         within: URL(fileURLWithPath: holder).deletingLastPathComponent())
            }
        }

        for name in ["safe", "similar", "linked"] {
            let item = try #require(result.allItems.first { $0.url.path == fx.resolve("~/Library/Caches/\(name)").path })
            #expect(item.canTrash, "\(name)")
            #expect(item.isPreselected, "\(name)")
        }
        #expect(QuickCleanPlan(result: result).items.allSatisfy {
            !$0.url.path.hasSuffix("/photo-holder") && !$0.url.path.hasSuffix("/deep")
        })
        #expect(FileManager.default.fileExists(atPath: photo.path))
        #expect(FileManager.default.fileExists(atPath: safe.path))
    }

    @Test func incompletelyReadCacheFoldersAreNotPreselected() async throws {
        guard geteuid() != 0 else { return }
        let fx = try Fixture(); defer { fx.remove() }
        try fx.file("~/Library/Caches/partial/data.bin", bytes: 9_000)
        let hidden = try fx.dir("~/Library/Caches/partial/hidden")
        try fx.file("~/Library/Caches/partial/hidden/Archive.photoslibrary/database", bytes: 9_000)
        fx.lock(hidden)

        let result = await scanner(fx, only: [CleanupCatalog.userCaches]).scan()
        let item = try #require(result.allItems.first)
        #expect(!item.selected)
        #expect(item.cleaningTier == .reviewRequired)
        #expect(result.preselectedIDs.isEmpty)
    }

    private func populate(_ fx: Fixture) throws {
        try fx.file("~/Library/Caches/com.example.app/data.bin", bytes: 12_000)
        try fx.file("~/Library/Logs/Example/run.log", bytes: 8_000)
        try fx.file("~/Library/Preferences/com.example.broken.plist", contents: Data("broken".utf8))
        try fx.file("~/Library/Preferences/ByHost/com.example.host.plist", contents: Data("broken host".utf8))
    }

    @Test func cleanupCancelledBeforeStartingReturnsNoFilesOrFolders() async throws {
        let fx = try Fixture(); defer { fx.remove() }
        try populate(fx)
        let scan = scanner(fx)
        let complete = await scan.scan()
        #expect(complete.allItems.contains { !$0.isDirectory && $0.selected })

        let progress = ScanProgress()
        progress.cancel()
        let cancelled = await scan.scan(progress: progress, partialAfter: .zero)
        #expect(cancelled.wasCancelled)
        #expect(!cancelled.isPartial)
        #expect(cancelled.allItems.isEmpty)
        #expect(cancelled.preselectedIDs.isEmpty)
        #expect(Set(cancelled.categories.map(\.id)) == Set(CleanupCatalog.all.map(\.id)))
        #expect(progress.partial == nil)
    }

    @Test func cancellingCleanupKeepsFinishedCategoriesAndDropsInterruptedFiles() async throws {
        let fx = try Fixture(); defer { fx.remove() }
        try populate(fx)
        let gate = try RegressionPreferenceGate(fx)
        defer { gate.release() }
        let categories = [CleanupCatalog.userCaches, CleanupCatalog.userLogs, CleanupCatalog.brokenPreferences]
        let scan = scanner(fx, only: categories)
        let progress = ScanProgress()
        let task = Task { await scan.scan(progress: progress, partialAfter: .zero) }

        var partial: ModuleResult?
        let deadline = ContinuousClock.now + .seconds(15)
        while ContinuousClock.now < deadline {
            if let current = progress.partial?.result {
                let finished = Set(current.categories.filter { !$0.isMeasuring }.map(\.id))
                if finished.contains(CleanupCatalog.userCaches.id), finished.contains(CleanupCatalog.userLogs.id),
                   gate.hasStarted {
                    partial = current
                    break
                }
            }
            try? await Task.sleep(for: .milliseconds(10))
        }
        progress.cancel()
        gate.release()
        let cancelled = await task.value

        let before = try #require(partial)
        #expect(cancelled.wasCancelled)
        #expect(!cancelled.isPartial)
        #expect(cancelled.categories.map(\.id) == categories.map(\.id))
        for category in before.categories where !category.isMeasuring {
            let retained = try #require(cancelled.categories.first { $0.id == category.id })
            #expect(!retained.items.isEmpty)
            #expect(retained.items == category.items)
        }
        let interrupted = try #require(cancelled.categories.first { $0.id == CleanupCatalog.brokenPreferences.id })
        #expect(interrupted.items.isEmpty)

        let fresh = await scan.scan()
        #expect(!fresh.wasCancelled)
        #expect(fresh.categories.first { $0.id == CleanupCatalog.brokenPreferences.id }?.items.count == 3)
    }
}

/// Holds one fixture preference read so the test can cancel while that category is still scanning.
private final class RegressionPreferenceGate: @unchecked Sendable {
    private typealias Implementation = @convention(c) (
        AnyObject, Selector, NSData, UInt,
        UnsafeMutablePointer<UInt>?,
        AutoreleasingUnsafeMutablePointer<NSError?>?
    ) -> AnyObject?

    private static let lock = NSLock()
    nonisolated(unsafe) private static var current: RegressionPreferenceGate?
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
            let gate = lock.withLock { () -> RegressionPreferenceGate? in
                guard let current, current.marker == data as Data else { return nil }
                current.started = true
                return current
            }
            if let gate, gate.semaphore.wait(timeout: .now() + 30) == .timedOut {
                Issue.record("The fixture preference read was not released")
            }
            return previous(cls, selector, data, options, format, error)
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
        return true
    }()

    private let semaphore = DispatchSemaphore(value: 0)
    private let marker: Data
    private var started = false
    private var released = false

    init(_ fx: Fixture) throws {
        marker = Data("blocked regression preference \(UUID().uuidString)".utf8)
        try fx.file("~/Library/Preferences/com.example.blocked.plist", contents: marker)
        try #require(Self.installed)
        Self.lock.withLock { Self.current = self }
    }

    var hasStarted: Bool { Self.lock.withLock { started } }

    func release() {
        Self.lock.withLock {
            guard !released else { return }
            released = true
            Self.current = nil
            semaphore.signal()
        }
    }

    deinit { release() }
}
