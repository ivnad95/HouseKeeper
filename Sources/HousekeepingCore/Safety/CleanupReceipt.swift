import Foundation

/// What a cleanup really did, in four honest numbers: what was selected, what moved to the Bin, what stayed behind,
/// and about how much space comes back once the Bin is emptied. Moving to the Bin frees nothing by itself, and bytes
/// shared with APFS clones or other hard links stay on disk, so `estimatedReclaimBytes` is never the moved size
/// unless nothing was shared. Pure arithmetic over a scan's items and a `TrashOutcome`: it decides nothing.
public struct CleanupReceipt: Sendable, Equatable {
    /// One selected item as the scan measured it.
    public struct Line: Sendable, Equatable {
        public let path: String
        public let bytes: Int64
        public let sharedBytes: Int64

        public init(path: String, bytes: Int64, sharedBytes: Int64 = 0) {
            self.path = path
            self.bytes = bytes
            self.sharedBytes = sharedBytes
        }

        public init(_ item: ScanItem) {
            self.init(path: item.url.path, bytes: item.allocatedSize, sharedBytes: item.sharedSize)
        }
    }

    /// Items asked for, not counting ones nested inside another selected item (they move with it).
    public let selectedCount: Int
    public let selectedBytes: Int64
    public let movedCount: Int
    /// What the move recorded (the figure History keeps).
    public let movedBytes: Int64
    /// Selected items that stayed where they were (blocked, held back, changed, failed).
    public let notMovedCount: Int
    public let notMovedBytes: Int64
    /// Part of the moved size that may stay on disk after the Bin is emptied (clones, other hard links). An upper bound.
    public let sharedBytes: Int64

    /// About what emptying the Bin gives back: the moved size minus the shared part. A best estimate, never below zero.
    public var estimatedReclaimBytes: Int64 { max(0, movedBytes - sharedBytes) }

    /// Moving items to the Bin doesn't free space until the Bin is emptied.
    public var reclaimedBytes: Int64 { 0 }

    /// True when the result fell short of the selection, so the screen should say why before showing a big number.
    public var fellShort: Bool { notMovedCount > 0 || sharedBytes > 0 }

    public init(selected: [Line], outcome: TrashOutcome) {
        // Items inside another selected item move with it; counting both would double the selection.
        let requests = selected.map { TrashRequest(url: URL(fileURLWithPath: $0.path), allowedRoot: URL(fileURLWithPath: "/")) }
        let keptPaths = Set(TrashService.removingNested(requests).map { PathUtils.normalize($0.url.path) })
        var seen = Set<String>()
        let top = selected.filter {
            let path = PathUtils.normalize($0.path)
            return keptPaths.contains(path) && seen.insert(path).inserted
        }
        let movedByPath = Dictionary(outcome.moved.map { (PathUtils.normalize($0.original), $0) },
                                     uniquingKeysWith: { first, _ in first })

        var moved: [(line: Line, entry: LedgerEntry)] = [], stayed: [Line] = []
        var unmatched: [Line] = []
        for line in top {
            if let entry = movedByPath[PathUtils.normalize(line.path)] {
                moved.append((line, entry))
            } else {
                unmatched.append(line)
            }
        }

        // The ledger records the real parent folder. A selection reached through a linked parent still moved.
        let matchedIDs = Set(moved.map { $0.entry.id })
        let remaining = outcome.moved.filter { !matchedIDs.contains($0.id) }
        if !unmatched.isEmpty && !remaining.isEmpty {
            var available: [String: LedgerEntry] = [:]
            for entry in remaining {
                let key = Self.location(entry.original)
                if available[key] == nil { available[key] = entry }
            }
            for line in unmatched {
                if let entry = available.removeValue(forKey: Self.location(line.path)) {
                    moved.append((line, entry))
                } else {
                    stayed.append(line)
                }
            }
        } else {
            stayed = unmatched
        }

        selectedCount = top.count
        selectedBytes = top.reduce(0) { $0 + max(0, $1.bytes) }
        movedCount = outcome.moved.count
        movedBytes = outcome.bytesFreed
        notMovedCount = stayed.count
        notMovedBytes = stayed.reduce(0) { $0 + max(0, $1.bytes) }
        // Shared bytes can't exceed the size they belong to, as scanned or as recorded when moved.
        let shared = moved.reduce(Int64(0)) { sum, pair in
            sum + max(0, min(pair.line.sharedBytes, pair.line.bytes, pair.entry.bytes))
        }
        sharedBytes = max(0, min(outcome.bytesFreed, shared))
    }

    private static func location(_ path: String) -> String {
        let normalized = PathUtils.normalize(path)
        return PathUtils.location(normalized) ?? normalized
    }
}

/// What moving a confirmed selection is expected to do. Only items that can move should be included.
public struct CleanupEstimate: Sendable, Equatable {
    public let movableBytes: Int64
    public let sharedBytes: Int64
    public var estimatedReclaimBytes: Int64 { max(0, movableBytes - sharedBytes) }

    public init(items: [ScanItem]) {
        let folded = ScanItemFolding.outermost(items)
        movableBytes = folded.reduce(0) { $0 + max(0, $1.allocatedSize) }
        sharedBytes = folded.reduce(0) { $0 + max(0, min($1.sharedSize, $1.allocatedSize)) }
    }
}
