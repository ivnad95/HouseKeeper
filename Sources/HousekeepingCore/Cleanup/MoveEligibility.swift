import Foundation

/// What a move would take right now: the one rule behind "estimated movable" on the results and review screens and
/// the count in the confirmation. It only predicts. `TrashService` and the act-time hold-back check everything again.
///
/// Items are folded first (a folder and something inside it are one move). An item is held when the pre-check found a
/// block, when its owner app is open, when it belongs to work in progress, or when a process has it open.
public struct MoveEligibility: Sendable {
    /// What is known about the Mac at one moment.
    public struct Conditions: Sendable {
        /// Pre-check results by item ID (`TrashService.blocker` with `checkDescendants`).
        public var blocks: [String: TrashBlock]
        public var openApps: Set<String>
        public var work: WorkSignals
        public var open: OpenFileSet
        /// The user chose "Move Anyway" for items in use: active projects and files a process has open no longer
        /// hold them back. Protected, guarded, locked and helper-needing items, and owner apps that are open, still do.
        public var ignoresOpenUse: Bool

        public init(blocks: [String: TrashBlock] = [:], openApps: Set<String> = [], work: WorkSignals = WorkSignals(),
                    open: OpenFileSet = OpenFileSet(), ignoresOpenUse: Bool = false) {
            self.blocks = blocks
            self.openApps = openApps
            self.work = work
            self.open = open
            self.ignoresOpenUse = ignoresOpenUse
        }
    }

    public let movable: [ScanItem]
    public let held: [ScanItem]
    public let movableBytes: Int64
    public let heldBytes: Int64

    /// Nothing selected.
    public static let empty = MoveEligibility(folded: [], heldIDs: [])

    public init(_ items: [ScanItem], conditions: Conditions) {
        let folded = ScanItemFolding.outermost(items)
        // "Move Anyway" drops only the work and open-file holds; open owner apps and every block still hold.
        let inUse = conditions.ignoresOpenUse
            ? InUse.heldBack(folded, openApps: conditions.openApps, work: WorkSignals(), open: OpenFileSet())
            : InUse.heldBack(folded, openApps: conditions.openApps, work: conditions.work, open: conditions.open)
        self.init(folded: folded, heldIDs: Set(conditions.blocks.keys).union(inUse.map(\.item.id)))
    }

    /// For a caller that already knows which items stay (the confirmation lists each with its reason).
    public init(_ items: [ScanItem], heldIDs: Set<String>) {
        self.init(folded: ScanItemFolding.outermost(items), heldIDs: heldIDs)
    }

    private init(folded: [ScanItem], heldIDs: Set<String>) {
        movable = folded.filter { !heldIDs.contains($0.id) }
        held = folded.filter { heldIDs.contains($0.id) }
        movableBytes = movable.reduce(0) { $0 + $1.allocatedSize }
        heldBytes = held.reduce(0) { $0 + $1.allocatedSize }
    }
}
