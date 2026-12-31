import Foundation

/// What a module has learnt about whether its items can move. The checks run in the background while the confirmation
/// makes its own, so this decides whose answer counts: the confirmation's, then the first pass to look at an item.
public struct MoveChecks: Sendable {
    public private(set) var conditions = MoveEligibility.Conditions()
    /// Items already looked at on disk, by ID.
    public private(set) var checked: Set<String> = []
    /// Work in progress and open files were read for this result. Until then no figure is an answer.
    public private(set) var signalsRead = false

    public init() {}

    public mutating func adopt(work: WorkSignals, open: OpenFileSet) {
        conditions.work = work
        conditions.open = open
        signalsRead = true
    }

    public mutating func adopt(openApps: Set<String>) { conditions.openApps = openApps }

    /// The confirmation's check of `ids`: newer than anything known, so a block it no longer finds is gone.
    public mutating func adopt(blocks: [String: TrashBlock], of ids: [String]) {
        for id in ids { conditions.blocks[id] = blocks[id] }
        checked.formUnion(ids)
    }

    /// A background pass that looked at `ids`. Items the confirmation checked in the meantime keep its answer.
    public mutating func record(blocks: [String: TrashBlock], of ids: [String]) {
        adopt(blocks: blocks, of: ids.filter { !checked.contains($0) })
    }

    /// The files may have changed: look at every item again.
    public mutating func forgetFiles() {
        checked = []
        conditions.blocks = [:]
    }

    /// A new scan: also wait for a new read of the work and the open files.
    public mutating func reset() { self = MoveChecks() }
}
