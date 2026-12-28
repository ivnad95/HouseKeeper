import Foundation

/// Live state of one category in a parallel Cleanup scan. Display only: it never authorises a removal.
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

    public init(info: CategoryInfo, state: State = .waiting) {
        id = info.id
        title = info.title
        symbol = info.symbol
        self.state = state
    }

    public var label: String {
        switch state {
        case .waiting: "Waiting"
        case .scanning: "Scanning…"
        case .cancelled: "Stopped"
        case .finished:
            if needsPermission { "Needs access" }
            else if itemCount == 0 { "Nothing found" }
            else { itemCount == 1 ? "1 item" : "\(itemCount) items" }
        }
    }
}

extension Array where Element == ScanCategoryStatus {
    public var finishedCategoryCount: Int { filter { $0.state == .finished }.count }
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
