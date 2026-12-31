import Foundation
import Testing
@testable import HousekeepingCore

/// "Estimated movable" and the confirmation's count come from this one rule.
@Suite("Move eligibility")
struct MoveEligibilityTests {
    static func item(_ path: String, bytes: Int64 = 100, owner: String? = nil, directory: Bool = false) -> ScanItem {
        let url = URL(fileURLWithPath: path)
        var item = ScanItem(url: url, allowedRoot: url.deletingLastPathComponent(), allocatedSize: bytes,
                            logicalSize: bytes, category: "userCaches", ownerBundleID: owner, ownerName: owner,
                            risk: .safe, isDirectory: directory, canTrash: true)
        item.quitOwnerFirst = owner != nil
        return item
    }

    @Test func everythingMovesWithNothingInTheWay() {
        let result = MoveEligibility([Self.item("/r/a"), Self.item("/r/b", bytes: 50)], conditions: .init())
        #expect(result.movable.map(\.id) == ["/r/a", "/r/b"])
        #expect(result.movableBytes == 150)
        #expect(result.held.isEmpty && result.heldBytes == 0)
    }

    @Test func aFolderAndItsContentCountOnce() {
        let result = MoveEligibility([Self.item("/r/dir", bytes: 100, directory: true), Self.item("/r/dir/in", bytes: 40)],
                                     conditions: .init())
        #expect(result.movable.map(\.id) == ["/r/dir"])
        #expect(result.movableBytes == 100)
    }

    /// The old headline skipped three of these four, so it could promise more than the confirmation.
    @Test func blocksOpenAppsWorkAndOpenFilesAllHoldItemsBack() {
        let items = [Self.item("/r/locked"), Self.item("/r/cache", owner: "com.example.App"),
                     Self.item("/r/project/build"), Self.item("/r/log", bytes: 7), Self.item("/r/free", bytes: 11)]
        let conditions = MoveEligibility.Conditions(
            blocks: ["/r/locked": .locked], openApps: ["com.example.app"],
            work: WorkSignals(workplaces: [.init(path: "/r/project", reason: "Open in an editor")]),
            open: OpenFileSet(entries: [.init(path: "/r/log", command: "tail")]))
        let result = MoveEligibility(items, conditions: conditions)
        #expect(result.movable.map(\.id) == ["/r/free"])
        #expect(result.movableBytes == 11)
        #expect(Set(result.held.map(\.id)) == ["/r/locked", "/r/cache", "/r/project/build", "/r/log"])
    }

    /// "Move Anyway" drops the work and open-file holds only: blocks and open owner apps still hold their items.
    @Test func moveAnywayDropsWorkAndOpenFilesButKeepsBlocksAndOwnerApps() {
        let items = [Self.item("/r/cache", owner: "com.example.App"), Self.item("/r/project/build"),
                     Self.item("/r/log"), Self.item("/r/locked"), Self.item("/r/free")]
        let conditions = MoveEligibility.Conditions(
            blocks: ["/r/locked": .locked], openApps: ["com.example.app"],
            work: WorkSignals(workplaces: [.init(path: "/r/project", reason: "Open in an editor")]),
            open: OpenFileSet(entries: [.init(path: "/r/log", command: "tail")]), ignoresOpenUse: true)
        let result = MoveEligibility(items, conditions: conditions)
        #expect(Set(result.movable.map(\.id)) == ["/r/project/build", "/r/log", "/r/free"])
        #expect(Set(result.held.map(\.id)) == ["/r/cache", "/r/locked"])
    }

    @Test func theKnownHeldFormAgreesWithTheRule() {
        let items = [Self.item("/r/a"), Self.item("/r/b", owner: "com.example.App")]
        let byRule = MoveEligibility(items, conditions: .init(openApps: ["com.example.App"]))
        let byList = MoveEligibility(items, heldIDs: ["/r/b"])
        #expect(byRule.movable == byList.movable && byRule.heldBytes == byList.heldBytes)
    }

    /// A lock inside a folder is only found when the pre-check looks at descendants, as the confirmation does.
    @Test func aNestedLockIsHeldLikeInTheConfirmation() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let nested = try fx.file("~/Library/Caches/com.example.app/inner/locked.bin")
        try fx.flag(nested, UF_IMMUTABLE)
        let folder = fx.resolve("~/Library/Caches/com.example.app")
        let trash = TrashService(roots: fx.roots)
        let subject = ScanItem(url: folder, allowedRoot: fx.resolve("~/Library/Caches"), allocatedSize: 100,
                               logicalSize: 100, category: "userCaches", risk: .safe, isDirectory: true, canTrash: true)
        let block = trash.blocker(for: subject.url, within: subject.allowedRoot, module: .cleanup, checkDescendants: true)
        #expect(block == .locked)
        let result = MoveEligibility([subject], conditions: .init(blocks: block.map { [subject.id: $0] } ?? [:]))
        #expect(result.movable.isEmpty && result.heldBytes == 100)
    }
}
