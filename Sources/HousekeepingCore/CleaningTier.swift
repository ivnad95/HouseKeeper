import Foundation

/// How Housekeeper classifies an item for the review and confirm flows.
public enum CleaningTier: String, Codable, Sendable, CaseIterable, Identifiable {
    case recommended
    case reviewRequired
    case advanced
    case protected

    public var id: String { rawValue }

    /// British English labels shown in the interface.
    public var title: String {
        switch self {
        case .recommended: "Recommended"
        case .reviewRequired: "Review required"
        case .advanced: "Advanced"
        case .protected: "Protected"
        }
    }

    public var symbol: String {
        switch self {
        case .recommended: "checkmark.seal.fill"
        case .reviewRequired: "hand.raised.fill"
        case .advanced: "wrench.and.screwdriver"
        case .protected: "lock.fill"
        }
    }

    public var explanation: String {
        switch self {
        case .recommended:
            "Safe to move to the \(TrashWording.name). You can restore it afterwards."
        case .reviewRequired:
            "Check the path and the reason before you include it."
        case .advanced:
            "Check what depends on this item before you remove it."
        case .protected:
            "Housekeeper won't move this item. It may be system data or outside the allowed folder."
        }
    }
}

/// Category IDs that are never preselected and should read as advanced operations.
public enum CleaningTierCatalog: Sendable {
    public static let advancedCategories: Set<String> = [
        CleanupCatalog.trashBins.id,
        CleanupCatalog.iosBackups.id,
        CleanupCatalog.aiModels.id,
        CleanupCatalog.projectDependencies.id,
        CleanupCatalog.packageCaches.id,
        CleanupCatalog.simulatorCaches.id,
        CleanupCatalog.xcodeArchives.id,
        CleanupCatalog.deviceSupport.id,
        CleanupCatalog.systemCaches.id,
        CleanupCatalog.systemLogs.id,
    ]

    /// System Overview prefixes combined categories with the part that found them (`cleanup.packageCaches`).
    static func isAdvanced(_ category: String) -> Bool {
        if advancedCategories.contains(category) { return true }
        let prefix = SmartCarePart.cleanup.rawValue + "."
        return category.hasPrefix(prefix) && advancedCategories.contains(String(category.dropFirst(prefix.count)))
    }
}

/// Describes an item for display. Classification never changes selection or authorises a removal.
public enum CleaningTierClassifier: Sendable {
    /// - Parameter activity: Why the path is in active use (`WorkInProgress`), if known.
    /// - Parameter categoryActionable: False when the whole category is list-only.
    /// - Parameter pathError: A previous `PathGuard` refusal. Any refusal makes the item protected.
    /// - Parameter ambiguous: The item's project or owner is uncertain.
    public static func tier(
        for item: ScanItem,
        activity: String? = nil,
        categoryActionable: Bool = true,
        permission: PermissionNeed? = nil,
        pathError: PathGuardError? = nil,
        ambiguous: Bool = false
    ) -> CleaningTier {
        guard item.canTrash, categoryActionable, pathError == nil else { return .protected }
        if activity != nil || item.quitOwnerFirst { return .reviewRequired }
        if CleaningTierCatalog.isAdvanced(item.category) || permission == .administrator { return .advanced }
        if item.risk == .review || ambiguous || permission == .fullDiskAccess { return .reviewRequired }
        return .recommended
    }

    public static func tier(
        for item: ScanItem,
        work: WorkSignals,
        categoryActionable: Bool = true,
        permission: PermissionNeed? = nil,
        pathError: PathGuardError? = nil,
        ambiguous: Bool = false
    ) -> CleaningTier {
        tier(for: item, activity: activity(for: item, work: work), categoryActionable: categoryActionable,
             permission: permission, pathError: pathError, ambiguous: ambiguous)
    }

    /// The same classification for every view that shows a category's items.
    public static func tier(for item: ScanItem, category: CategoryResult?, work: WorkSignals) -> CleaningTier {
        let result = tier(for: item, work: work, categoryActionable: category?.info.actionable ?? true,
                          permission: category?.needsPermission)
        if result == .recommended || result == .reviewRequired, let category,
           CleaningTierCatalog.isAdvanced(category.id),
           activity(for: item, work: work) == nil, !item.quitOwnerFirst {
            return .advanced
        }
        return result
    }

    /// Checks the path now, without walking descendants. Call outside repeated view rendering;
    /// the removal action validates the item again.
    public static func validatedTier(for item: ScanItem, category: CategoryResult? = nil,
                                     work: WorkSignals = WorkSignals(), pathGuard: PathGuard) -> CleaningTier {
        do {
            try pathGuard.validate(item.url, within: item.allowedRoot, checkDescendants: false)
        } catch {
            return tier(for: item, pathError: error)
        }
        return tier(for: item, category: category, work: work)
    }

    private static func activity(for item: ScanItem, work: WorkSignals) -> String? {
        guard !work.isEmpty else { return nil }
        if let project = item.project, let reason = work.activity(for: project) { return reason }
        return work.activity(for: item.url.path)
    }
}

extension ModuleResult {
    /// Share of categories that have finished measuring (1 when complete).
    public var measuredCategoryFraction: Double {
        guard !categories.isEmpty else { return 0 }
        let finished = categories.filter { !$0.isMeasuring }.count
        return Double(finished) / Double(categories.count)
    }
}
/// Path refusals recorded outside view rendering. Each path and allowed root is checked separately.
public struct CleaningPathValidation: Sendable, Equatable {
    private struct Key: Hashable, Sendable {
        let url: URL
        let allowedRoot: URL

        init(_ item: ScanItem) {
            url = item.url
            allowedRoot = item.allowedRoot
        }
    }

    private var refusals: [Key: PathGuardError] = [:]

    public init() {}

    /// Checks the items themselves without walking their descendants. Removal validates them again.
    public init(items: [ScanItem], pathGuard: PathGuard) {
        var resolvedRoots: [URL: String?] = [:]
        var checked: Set<Key> = []
        for item in items where item.canTrash {
            let key = Key(item)
            guard checked.insert(key).inserted else { continue }
            let root: String?
            if let cached = resolvedRoots[item.allowedRoot] {
                root = cached
            } else {
                root = PathUtils.realPath(item.allowedRoot.path)
                resolvedRoots.updateValue(root, forKey: item.allowedRoot)
            }
            guard let root else {
                refusals[key] = .allowedRootUnavailable(item.allowedRoot.path)
                continue
            }
            do {
                _ = try pathGuard.validate(item.url, withinReal: root, checkDescendants: false)
            } catch {
                refusals[key] = error
            }
        }
    }

    public func tier(for item: ScanItem, category: CategoryResult?, work: WorkSignals) -> CleaningTier {
        if refusals[Key(item)] != nil { return .protected }
        return CleaningTierClassifier.tier(for: item, category: category, work: work)
    }
}
