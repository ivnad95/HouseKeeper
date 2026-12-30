import Darwin
import Foundation
import Testing
@testable import HousekeepingCore

/// Removal failures and retries, using only files created inside a fixture root.
@Suite("Removal failure modes", .serialized)
struct RemovalFailureModeTests {
    private final class Context {
        let fx: Fixture
        let roots: Roots
        let trash: TrashService
        private var batches: [UUID] = []

        init() throws {
            fx = try Fixture()
            roots = Roots.fromEnvironment(["HK_ROOT": fx.root.path])
            trash = TrashService(roots: roots)
        }

        func item(_ url: URL, within root: URL) -> ScanItem {
            var walker = FileWalker()
            walker.measuresSharing = true
            let totals = walker.measure(url)
            var item = ScanItem(url: url, allowedRoot: root, allocatedSize: totals.allocated,
                                logicalSize: totals.logical, category: "userCaches", risk: .review,
                                isDirectory: totals.isDirectory, canTrash: true)
            item.sharedSize = totals.shared
            return item
        }

        func move(_ items: [ScanItem], unlock: Bool = false, restoreAccess: Bool = false) -> TrashOutcome {
            precondition(roots.isOverridden)
            for item in items {
                precondition(PathUtils.isStrictlyInside(PathUtils.normalize(item.url.path), fx.root.path))
                precondition(PathUtils.isInside(PathUtils.normalize(item.allowedRoot.path), fx.root.path))
            }
            let outcome = trash.moveToTrash(items.map {
                TrashRequest(url: $0.url, allowedRoot: $0.allowedRoot, knownBytes: $0.allocatedSize,
                             measuredAt: Date())
            }, module: .cleanup, unlockLocked: unlock, restoreAccess: restoreAccess)
            batches.append(outcome.batch)
            return outcome
        }

        func close() {
            for batch in batches.reversed() {
                _ = trash.undo(batch: batch)
            }
            // If a test replaced an item, remove only the fixture entries this context moved.
            for batch in batches {
                for entry in trash.ledger.entries(inBatch: batch) {
                    var info = stat()
                    if lstat(entry.trashed, &info) == 0, entry.inode == UInt64(info.st_ino) {
                        try? FileManager.default.removeItem(atPath: entry.trashed)
                    }
                }
            }
            fx.remove()
        }
    }

    private func exists(_ url: URL) -> Bool { PathUtils.lstatError(url.path) == 0 }

    @Test func readOnlyParentReportsFailureAndAllowsExplicitRetry() throws {
        try #require(geteuid() != 0)
        let c = try Context(); defer { c.close() }
        let root = try c.fx.dir("~/Library/Caches")
        let blocked = try c.fx.file("~/Library/Caches/readonly/data.bin", bytes: 8_000)
        let parent = blocked.deletingLastPathComponent()
        let free = try c.fx.file("~/Library/Caches/free.bin", bytes: 8_000)
        defer { chmod(parent.path, 0o755) }
        try #require(chmod(parent.path, 0o555) == 0)

        let first = c.move([c.item(blocked, within: root), c.item(free, within: root)])
        #expect(first.moved.map(\.original) == [free.path])
        #expect(first.failures.count == 1)
        #expect(first.failures.first?.block == .needsOwnerWrite)
        #expect(exists(blocked) && !exists(free))
        var info = stat()
        lstat(parent.path, &info)
        #expect(info.st_mode & 0o777 == 0o555)

        let retry = c.move([c.item(blocked, within: root)], restoreAccess: true)
        #expect(retry.failures.isEmpty)
        #expect(retry.moved.map(\.original) == [blocked.path])
    }

    @Test func lockedFileStaysUntilUserConfirmsUnlock() throws {
        let c = try Context(); defer { c.close() }
        let root = try c.fx.dir("~/Library/Caches")
        let file = try c.fx.file("~/Library/Caches/locked.bin", bytes: 8_000)
        try c.fx.flag(file, UF_IMMUTABLE)
        let item = c.item(file, within: root)

        let refused = c.move([item])
        #expect(refused.moved.isEmpty)
        #expect(refused.failures.first?.block == .locked)
        #expect(exists(file))
        #expect(c.trash.ledger.all.isEmpty)

        let unlocked = c.move([item], unlock: true)
        #expect(unlocked.failures.isEmpty && unlocked.moved.count == 1)
        #expect(!exists(file))
        #expect(c.trash.undo(batch: unlocked.batch).restored.count == 1)
        #expect(exists(file))
    }

    @Test func unreadableDescendantRefusesRemoval() throws {
        try #require(geteuid() != 0)
        let c = try Context(); defer { c.close() }
        let root = try c.fx.dir("~/Library/Caches")
        let secret = try c.fx.file("~/Library/Caches/app/private/data.bin", bytes: 8_000)
        let folder = root.appendingPathComponent("app")
        let locked = secret.deletingLastPathComponent()
        let item = c.item(folder, within: root)
        c.fx.lock(locked)
        defer { chmod(locked.path, 0o755) }

        let outcome = c.move([item])
        #expect(outcome.moved.isEmpty && outcome.failures.count == 1)
        #expect(exists(folder))
        chmod(locked.path, 0o755)
        #expect(try Data(contentsOf: secret).count == 8_000)
        #expect(c.move([item]).moved.count == 1)
    }

    @Test func openFileHoldsItsFolderUntilTheDescriptorCloses() async throws {
        let c = try Context(); defer { c.close() }
        let root = try c.fx.dir("~/Library/Caches")
        let file = try c.fx.file("~/Library/Caches/tool/nested/data.bin", bytes: 8_000)
        let sibling = try c.fx.file("~/Library/Caches/tool-old/data.bin", bytes: 8_000)
        let heldItem = c.item(root.appendingPathComponent("tool"), within: root)
        let freeItem = c.item(root.appendingPathComponent("tool-old"), within: root)
        var fd = open(file.path, O_RDONLY)
        try #require(fd >= 0)
        defer { if fd >= 0 { close(fd) } }

        func snapshot() async -> OpenFileSet {
            // Report only this test's descriptor, without inspecting other processes.
            let output = fd >= 0 ? "p1\ncfixture-tool\nf\(fd)\ntREG\nn\(file.path)\n" : ""
            return await OpenFiles.snapshot(runner: RecordingCommandRunner { _, _ in
                CommandResult(status: 0, stdout: output, stderr: "")
            })
        }
        let open = await snapshot()
        let held = InUse.heldBack([heldItem, freeItem], openApps: [], work: WorkSignals(), open: open)
        #expect(held.map(\.item.id) == [heldItem.id])
        #expect(held.first?.reason == OpenFiles.heldBackReason("fixture-tool"))
        let heldIDs = Set(held.map(\.item.id))
        let first = c.move([heldItem, freeItem].filter { !heldIDs.contains($0.id) })
        #expect(first.moved.map(\.original) == [freeItem.url.path])
        #expect(exists(file) && !exists(sibling))

        close(fd)
        fd = -1
        let closed = await snapshot()
        let remaining = InUse.heldBack([heldItem], openApps: [], work: WorkSignals(), open: closed)
        #expect(remaining.isEmpty)
        #expect(c.move([heldItem]).moved.count == 1)
    }

    @Test func unavailableOpenFileCheckHoldsOwnerSensitiveCache() async throws {
        let c = try Context(); defer { c.close() }
        let root = try c.fx.dir("~/Library/Caches")
        let file = try c.fx.file("~/Library/Caches/browser/data.bin", bytes: 8_000)
        var item = c.item(file.deletingLastPathComponent(), within: root)
        item.quitOwnerFirst = true
        let open = await OpenFiles.snapshot(runner: RecordingCommandRunner { _, _ in
            CommandResult(status: 1, stdout: "", stderr: "unavailable")
        })
        let held = InUse.heldBack([item], openApps: [], work: WorkSignals(), open: open)
        #expect(held.count == 1)
        #expect(held.first?.reason == OpenFiles.uncheckedReason)
        let ids = Set(held.map(\.item.id))
        let outcome = c.move([item].filter { !ids.contains($0.id) })
        #expect(outcome.moved.isEmpty && exists(file))
    }

    @Test func symlinkSubstitutionAfterScanIsRefused() throws {
        let c = try Context(); defer { c.close() }
        let root = try c.fx.dir("~/Library/Caches")
        let original = try c.fx.file("~/Library/Caches/app/data.bin", bytes: 8_000)
        let outside = try c.fx.file("/outside/data.bin", bytes: 9_000)
        let item = c.item(original, within: root)
        let folder = original.deletingLastPathComponent()
        try FileManager.default.moveItem(at: folder, to: c.fx.resolve("/saved-app"))
        try c.fx.symlink("~/Library/Caches/app", to: outside.deletingLastPathComponent().path)

        let outcome = c.move([item])
        #expect(outcome.moved.isEmpty && outcome.failures.count == 1)
        #expect(try Data(contentsOf: outside).count == 9_000)
        #expect(exists(c.fx.resolve("/saved-app/data.bin")))

        let direct = try c.fx.symlink("~/Library/Caches/direct", to: outside.path)
        let dangling = try c.fx.symlink("~/Library/Caches/dangling", to: c.fx.resolve("/missing").path)
        let cycle = try c.fx.symlink("~/Library/Caches/cycle", to: root.appendingPathComponent("cycle").path)
        let refused = c.move([direct, dangling, cycle].map { c.item($0, within: root) })
        #expect(refused.moved.isEmpty && refused.failures.count == 3)
        #expect(exists(direct) && exists(dangling) && exists(cycle))
        #expect(exists(outside))
    }

    @Test func movingFolderWithInternalSymlinkPreservesTarget() throws {
        let c = try Context(); defer { c.close() }
        let root = try c.fx.dir("~/Library/Caches")
        let file = try c.fx.file("~/Library/Caches/app/data.bin", bytes: 8_000)
        let outside = try c.fx.file("/outside/keep.bin", bytes: 64_000)
        let link = try c.fx.symlink("~/Library/Caches/app/outside", to: outside.deletingLastPathComponent().path)
        let folder = file.deletingLastPathComponent()
        let item = c.item(folder, within: root)
        #expect(item.logicalSize < 64_000)

        let outcome = c.move([item])
        #expect(outcome.failures.isEmpty && outcome.moved.count == 1)
        #expect(!exists(folder))
        #expect(try Data(contentsOf: outside).count == 64_000)
        #expect(c.trash.undo(batch: outcome.batch).restored.count == 1)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path)
                == outside.deletingLastPathComponent().path)
    }

    @Test func removingCloneAndHardLinkReportsSharedSpace() throws {
        let c = try Context(); defer { c.close() }
        let root = try c.fx.dir("~/Library/Caches")
        let data = ClutterTest.random(256_000)
        let original = try c.fx.file("~/Desktop/original.bin", contents: data)
        let clone = root.appendingPathComponent("clone.bin")
        try #require(clonefile(original.path, clone.path, 0) == 0)
        let hard = root.appendingPathComponent("hard.bin")
        let hardSource = try c.fx.file("~/Desktop/hard-source.bin", contents: ClutterTest.random(128_000))
        try #require(link(hardSource.path, hard.path) == 0)
        let independent = try c.fx.file("~/Library/Caches/independent.bin", contents: ClutterTest.random(64_000))

        let items = [clone, hard, independent].map { c.item($0, within: root) }
        #expect(items[0].sharedSize == items[0].allocatedSize)
        #expect(items[1].sharedSize == items[1].allocatedSize)
        #expect(items[2].sharedSize == 0)

        let outcome = c.move(items)
        #expect(outcome.failures.isEmpty && outcome.moved.count == 3)
        let receipt = CleanupReceipt(selected: items.map(CleanupReceipt.Line.init), outcome: outcome)
        #expect(receipt.sharedBytes == items[0].allocatedSize + items[1].allocatedSize)
        #expect(receipt.estimatedReclaimBytes == items[2].allocatedSize)
        #expect(try Data(contentsOf: original) == data)
        #expect(try Data(contentsOf: hardSource).count == 128_000)

        #expect(c.trash.undo(batch: outcome.batch).restored.count == 3)
        #expect(try Data(contentsOf: clone) == data)
    }
}
