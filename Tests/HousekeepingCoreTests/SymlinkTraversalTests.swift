import Darwin
import Foundation
import Testing
@testable import HousekeepingCore

@Suite("Symbolic link traversal")
struct SymlinkTraversalTests {
    enum Substitution: String, CaseIterable, Sendable {
        case itemToOutsideDirectory
        case parentToOutsideDirectory
        case parentToProtectedDirectory
        case itemToProtectedDirectory
        case parentToAllowedRoot
        case danglingItem
        case cyclicItem
        case siblingWithSharedPrefix
    }

    private func expectRefused(_ f: SafetyFixture, _ url: URL, within root: URL,
                               sourceLocation: SourceLocation = #_sourceLocation) {
        let pathGuard = f.service.pathGuard
        for descendants in [false, true] {
            #expect(throws: PathGuardError.self, sourceLocation: sourceLocation) {
                try pathGuard.validate(url, within: root, checkDescendants: descendants)
            }
        }
        #expect(!pathGuard.allows(url, within: root), sourceLocation: sourceLocation)
        if let real = PathUtils.realPath(root.path) {
            #expect(!pathGuard.allows(url, withinReal: real), sourceLocation: sourceLocation)
        }
    }

    @Test(arguments: Substitution.allCases, [false, true])
    func substitutionAfterScanIsRejected(substitution: Substitution, cached: Bool) async throws {
        let f = try SafetyFixture()
        let fx = f.fx
        let caches = try fx.dir("~/Library/Caches")
        try fx.file("~/Library/Caches/com.example.parent/com.example.item/data.bin", bytes: 8_000)
        let parent = fx.resolve("~/Library/Caches/com.example.parent")
        let item = parent.appendingPathComponent("com.example.item")

        // Matching names let a substituted parent lead to an existing file elsewhere.
        try fx.file("/outside/com.example.item/data.bin", bytes: 9_000)
        try fx.file("~/Library/Keychains/com.example.item/data.bin", bytes: 9_000)
        try fx.file("~/Library/Caches-old/com.example.item/data.bin", bytes: 9_000)
        try fx.file("~/Library/Caches/com.example.item/data.bin", bytes: 9_000)

        let scanned = await f.scanner(only: [CleanupCatalog.userCaches]).scan()
        let scannedParent = try #require(scanned.allItems.first { $0.url.path == parent.path })
        try #require(scannedParent.canTrash)
        try f.service.pathGuard.validate(item, within: caches)

        switch substitution {
        case .itemToOutsideDirectory:
            try f.replace(item, withLinkTo: fx.resolve("/outside/com.example.item").path)
        case .parentToOutsideDirectory:
            try f.replace(parent, withLinkTo: fx.resolve("/outside").path)
        case .parentToProtectedDirectory:
            try f.replace(parent, withLinkTo: fx.resolve("~/Library/Keychains").path)
        case .itemToProtectedDirectory:
            try f.replace(item, withLinkTo: fx.resolve("~/Library/Keychains/com.example.item").path)
        case .parentToAllowedRoot:
            try f.replace(parent, withLinkTo: caches.path)
        case .danglingItem:
            try f.replace(item, withLinkTo: fx.resolve("/outside/missing").path)
        case .cyclicItem:
            try f.replace(item, withLinkTo: item.path)
        case .siblingWithSharedPrefix:
            try f.replace(parent, withLinkTo: fx.resolve("~/Library/Caches-old").path)
        }

        let before = try f.snapshot()
        if substitution == .parentToAllowedRoot {
            // The parent itself now resolves to the allowed root, which must never be moved.
            expectRefused(f, parent, within: caches)
            let outcome = f.service.moveToTrash(
                [SafetyFixture.request(scannedParent, cached: cached)], module: .cleanup)
            #expect(outcome.moved.isEmpty)
            #expect(outcome.failures.count == 1)
        } else {
            expectRefused(f, item, within: caches)
            let request = TrashRequest(url: item, allowedRoot: caches,
                                       knownBytes: cached ? 8_000 : nil,
                                       measuredAt: cached ? Date() : nil)
            for recovery in [false, true] {
                let outcome = f.service.moveToTrash([request], module: .cleanup,
                                                    unlockLocked: recovery, restoreAccess: recovery)
                #expect(outcome.moved.isEmpty)
                #expect(outcome.failures.count == 1)
            }
        }
        #expect(f.service.ledger.all.isEmpty)
        #expect(try f.snapshot() == before)
    }

    @Test func relativeLinkChainsCannotLeaveTheAllowedRoot() throws {
        let f = try SafetyFixture()
        let fx = f.fx
        let caches = try fx.dir("~/Library/Caches")
        let outside = try fx.file("/outside/precious.txt", bytes: 8_000)
        let inside = try fx.file("~/Library/Caches/real/data.bin", bytes: 8_000)

        // caches -> Library -> home -> ... -> fixture root
        let depth = caches.path.dropFirst(fx.root.path.count).split(separator: "/").count
        let upward = Array(repeating: "..", count: depth).joined(separator: "/")
        try fx.symlink("~/Library/Caches/first", to: "second")
        try fx.symlink("~/Library/Caches/second", to: "\(upward)/outside")
        try fx.symlink("~/Library/Caches/safe", to: "real")
        try fx.symlink("~/Library/Caches/root", to: ".")
        try fx.symlink("~/Library/Caches/loop-a", to: "loop-b")
        try fx.symlink("~/Library/Caches/loop-b", to: "loop-a")

        let before = try f.snapshot()
        let refused = [
            "first", "first/precious.txt", "second/precious.txt", "root", "loop-a", "loop-b",
        ].map { caches.appendingPathComponent($0) }
        for url in refused { expectRefused(f, url, within: caches) }

        for url in refused {
            let outcome = f.service.moveToTrash([TrashRequest(url: url, allowedRoot: caches)], module: .cleanup)
            #expect(outcome.moved.isEmpty, "\(url.path)")
            #expect(outcome.failures.count == 1, "\(url.path)")
        }
        #expect(try f.snapshot() == before)
        #expect(FileManager.default.fileExists(atPath: outside.path))

        // A link whose target stays inside the allowed root remains a valid item.
        let safe = caches.appendingPathComponent("safe")
        #expect(try f.service.pathGuard.validate(safe, within: caches).path == safe.path)
        #expect(try f.service.pathGuard.validate(safe.appendingPathComponent("data.bin"), within: caches).path
                == inside.path)
    }

    @Test func substitutionDuringBatchDoesNotAffectOtherItems() async throws {
        let f = try SafetyFixture()
        let fx = f.fx
        let caches = try fx.dir("~/Library/Caches")
        let first = try fx.file("~/Library/Caches/a-first.bin", bytes: 8_000)
        let changed = try fx.file("~/Library/Caches/b-changed/data.bin", bytes: 8_000).deletingLastPathComponent()
        let last = try fx.file("~/Library/Caches/c-last.bin", bytes: 8_000)
        let outside = try fx.file("/outside/precious.txt", bytes: 8_000)
        let outsidePath = outside.deletingLastPathComponent().path
        let saved = fx.resolve("/saved")
        let changedPath = changed.path

        let requests = [first, changed, last].map { TrashRequest(url: $0, allowedRoot: caches) }
        let outcome = f.service.moveToTrash(requests, module: .cleanup, progress: { _, _, current in
            if current == changedPath {
                do {
                    try FileManager.default.moveItem(atPath: changedPath, toPath: saved.path)
                    try FileManager.default.createSymbolicLink(atPath: changedPath, withDestinationPath: outsidePath)
                } catch {
                    Issue.record("Could not substitute fixture path: \(error)")
                }
            }
        })

        #expect(Set(outcome.moved.map(\.original)) == [first.path, last.path])
        #expect(outcome.failures.map(\.path) == [changed.path])
        #expect(try Data(contentsOf: outside) == Data(repeating: 0x61, count: 8_000))
        #expect(FileManager.default.fileExists(atPath: saved.appendingPathComponent("data.bin").path))
        #expect(Set(f.service.ledger.all.map(\.original)) == [first.path, last.path])

        let undo = f.service.undo(batch: outcome.batch)
        #expect(undo.failures.isEmpty)
        #expect(FileManager.default.fileExists(atPath: first.path))
        #expect(FileManager.default.fileExists(atPath: last.path))
    }

    @Test func scansDoNotFollowCyclesOrLinksOutOfTheirFolders() async throws {
        let f = try SafetyFixture()
        let fx = f.fx
        let outside = try fx.file("/outside/project/node_modules/big.bin", bytes: 1_000_000)
        try fx.file("/outside/project/package-lock.json")
        try fx.file("/outside/project/node_modules/.package-lock.json")
        try CleanupProjectTests.ageTree(fx, "/outside/project", days: 90)

        try fx.file("~/Library/Caches/com.example.app/data.bin", bytes: 8_000)
        try fx.symlink("~/Library/Caches/com.example.app/outside", to: fx.resolve("/outside").path)
        try fx.symlink("~/Library/Caches/com.example.app/cycle", to: fx.resolve("~/Library/Caches").path)
        try fx.symlink("~/Library/Caches/com.example.app/missing", to: fx.resolve("/missing").path)
        try fx.dir("~/Developer")
        try fx.symlink("~/Developer/linked", to: fx.resolve("/outside/project").path)
        try fx.symlink("~/Developer/cycle", to: fx.home.path)

        let before = try f.snapshot()
        let cache = fx.resolve("~/Library/Caches/com.example.app")
        let measured = FileWalker().measure(cache)
        #expect(measured.logical < 100_000)

        let cleanup = await f.scanner().scan()
        #expect(!cleanup.wasCancelled)
        #expect(cleanup.allItems.contains { $0.url.path == cache.path })
        #expect(cleanup.totalSize < 1_000_000)
        #expect(!cleanup.allItems.contains {
            $0.url.path.hasPrefix(fx.resolve("/outside").path + "/")
                || $0.url.path.hasPrefix(fx.resolve("~/Developer/linked").path)
        })

        let visited = SafetyRecorder()
        var scanner = SpaceScanner.keepingAll
        scanner.willReadFolder = { visited.add($0) }
        let tree = scanner.scan(fx.home)
        #expect(!tree.stats.wasStopped)
        #expect(!visited.values.contains { PathUtils.isInside($0, fx.resolve("/outside").path) })
        #expect(Set(visited.values).count == visited.values.count)
        #expect(tree.root.size < 1_000_000)
        #expect(FileManager.default.fileExists(atPath: outside.path))
        #expect(try f.snapshot() == before)
    }

    @Test func spaceScanDoesNotEnterFolderReplacedByLink() throws {
        let f = try SafetyFixture()
        let fx = f.fx
        try fx.file("~/Scan/folder/inside.bin", bytes: 40_000)
        try fx.file("/outside/private.bin", bytes: 200_000)
        let folder = fx.resolve("~/Scan/folder").path
        let saved = fx.resolve("/saved").path
        let outside = fx.resolve("/outside").path

        var scanner = SpaceScanner.keepingAll
        scanner.threadCount = 1
        scanner.willReadFolder = { path in
            guard path == folder else { return }
            do {
                try FileManager.default.moveItem(atPath: folder, toPath: saved)
                try FileManager.default.createSymbolicLink(atPath: folder, withDestinationPath: outside)
            } catch {
                Issue.record("Could not substitute fixture folder: \(error)")
            }
        }
        let tree = scanner.scan(fx.resolve("~/Scan"))
        let node = try #require(tree.node("folder"))
        #expect(node.status == .unreadable)
        #expect(tree.node("folder/private.bin") == nil)
        #expect(tree.root.size == 0)
        let policy = SpaceLensPolicy(roots: f.roots, pathGuard: f.service.pathGuard)
        #expect(!policy.isSelectable(node.id, in: tree))
    }

    @Test func spaceSelectionIsRecheckedAfterParentSubstitution() throws {
        let f = try SafetyFixture()
        let fx = f.fx
        try fx.file("~/Scan/parent/file.bin", bytes: 40_000)
        let outside = try fx.file("/outside/file.bin", bytes: 40_000)
        let tree = SpaceScanner.keepingAll.scan(fx.resolve("~/Scan"))
        let policy = SpaceLensPolicy(roots: f.roots, pathGuard: f.service.pathGuard)
        let node = try #require(tree.node("parent/file.bin"))
        var selection = SpaceSelection()
        let selected = selection.toggle(node.id, in: tree, policy: policy)
        try #require(selected)

        try f.replace(fx.resolve("~/Scan/parent"), withLinkTo: fx.resolve("/outside").path)
        let before = try f.snapshot()
        let result = SpaceLensActions.trash(selection, in: tree, policy: policy, service: f.service)
        #expect(result.outcome.moved.isEmpty)
        #expect(result.refused.contains(node.id) || result.outcome.failures.count == 1)
        #expect(FileManager.default.fileExists(atPath: outside.path))
        #expect(try f.snapshot() == before)
    }

    @Test func removingFolderWithInternalLinkPreservesLinkTarget() throws {
        let f = try SafetyFixture()
        let fx = f.fx
        let outside = try fx.file("/outside/precious.txt", bytes: 8_000)
        try fx.file("~/Library/Caches/com.example.app/data.bin", bytes: 8_000)
        let link = try fx.symlink("~/Library/Caches/com.example.app/link", to: outside.path)
        let folder = link.deletingLastPathComponent()
        let before = try f.snapshot()

        let outcome = f.service.moveToTrash(
            [TrashRequest(url: folder, allowedRoot: fx.resolve("~/Library/Caches"))],
            module: .cleanup, unlockLocked: true, restoreAccess: true)
        #expect(outcome.failures.isEmpty)
        try #require(outcome.moved.count == 1)
        #expect(try Data(contentsOf: outside) == Data(repeating: 0x61, count: 8_000))

        let undo = f.service.undo(batch: outcome.batch)
        #expect(undo.failures.isEmpty)
        #expect(try f.snapshot() == before)
    }

    @Test func undoDoesNotRestoreThroughParentReplacedByOutsideLink() throws {
        let f = try SafetyFixture()
        let fx = f.fx
        let caches = try fx.dir("~/Library/Caches")
        let item = try fx.file("~/Library/Caches/parent/data.bin", bytes: 8_000)
        try fx.dir("/outside")
        let outcome = f.service.moveToTrash([TrashRequest(url: item, allowedRoot: caches)], module: .cleanup)
        let entry = try #require(outcome.moved.first)

        let parent = item.deletingLastPathComponent()
        try f.replace(parent, withLinkTo: fx.resolve("/outside").path)
        let refused = f.service.undo(batch: outcome.batch)
        #expect(refused.restored.isEmpty)
        #expect(refused.failures.count == 1)
        #expect(try FileManager.default.contentsOfDirectory(atPath: fx.resolve("/outside").path).isEmpty)
        #expect(FileManager.default.fileExists(atPath: entry.trashed))
        #expect(f.service.ledger.all.count == 1)

        try FileManager.default.removeItem(at: parent)
        try FileManager.default.moveItem(at: fx.resolve("/saved"), to: parent)
        let restored = f.service.undo(batch: outcome.batch)
        #expect(restored.failures.isEmpty)
        #expect(restored.restored.count == 1)
        #expect(FileManager.default.fileExists(atPath: item.path))
    }
}

final class SafetyRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [String] = []
    func add(_ value: String) { lock.withLock { stored.append(value) } }
    var values: [String] { lock.withLock { stored } }
}
