import Foundation

/// Live state of one category in a parallel Reclaim scan, or of one check in another module's scan. Display only: it never authorises a removal.
public struct ScanCategoryStatus: Sendable, Identifiable, Equatable {
    public enum State: Sendable, Equatable {
        case waiting, scanning, finished, cancelled
    }

    public let id: String
    public let title: String
    public let symbol: String
    public var state: State
    public var itemCount = 0
    public var bytes: Int64 = 0
    public var needsPermission = false
    private var unitOne = "item"
    private var unitMany = "items"

    public init(info: CategoryInfo, state: State = .waiting) {
        id = info.id
        title = info.title
        symbol = info.symbol
        self.state = state
    }

    /// One check of a module that isn't split into cleaning categories. `unit` names what it counts.
    init(step id: String, title: String, symbol: String, unit: (one: String, many: String)) {
        self.id = id
        self.title = title
        self.symbol = symbol
        state = .waiting
        unitOne = unit.one
        unitMany = unit.many
    }

    public var label: String {
        switch state {
        case .waiting: "Waiting"
        case .scanning: "Scanning…"
        case .cancelled: "Stopped"
        case .finished:
            if needsPermission { "Needs access" }
            else if itemCount == 0 { "Nothing found" }
            else { itemCount == 1 ? "1 \(unitOne)" : "\(itemCount.formatted()) \(unitMany)" }
        }
    }
}

extension Array where Element == ScanCategoryStatus {
    public var finishedCategoryCount: Int { filter { $0.state == .finished }.count }
    /// What the finished categories found. Categories still running add nothing until they report.
    public var foundBytes: Int64 { reduce(0) { $0 + ($1.state == .finished ? $1.bytes : 0) } }
    public var foundItems: Int { reduce(0) { $0 + ($1.state == .finished ? $1.itemCount : 0) } }
    /// Finished categories that found something; it grows by one per real discovery.
    public var discoveryCount: Int { filter { $0.state == .finished && $0.itemCount > 0 }.count }
}

extension ModuleResult {
    /// Ends a partial result after the user stops scanning. Completed categories already shown stay as they are,
    /// so items the user moved or deselected don't return. Unfinished categories are removed.
    public func stopped(keeping newer: ModuleResult? = nil) -> ModuleResult {
        var kept: [CategoryResult] = []
        let latest = Dictionary((newer?.categories ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for category in categories {
            if category.isMeasuring {
                if let fresh = latest[category.id], !fresh.isMeasuring, !fresh.wasInterrupted {
                    kept.append(fresh)
                }
            } else if !category.wasInterrupted {
                kept.append(category)
            }
        }
        return ModuleResult(module: module, categories: kept, startedAt: startedAt,
                            finishedAt: newer?.finishedAt ?? Date(), wasCancelled: true)
    }

    /// The completed categories of a cancelled scan, with no measuring placeholders.
    public var completedCategoriesOnly: ModuleResult {
        var copy = self
        copy.wasCancelled = true
        copy.categories = categories.filter { !$0.isMeasuring && !$0.wasInterrupted }
        return copy
    }
}
