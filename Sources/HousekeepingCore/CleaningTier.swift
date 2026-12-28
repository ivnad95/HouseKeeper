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
            "High confidence and low risk when this category applies."
        case .reviewRequired:
            "Worth reading the path and reason before you include it."
        case .advanced:
            "Powerful cleanup; check consequences and dependencies first."
        case .protected:
            "Housekeeper will not move this; it may be system data or outside the allowed folder."
        }
    }

    /// The more cautious of two classifications for the same item.
    public func combining(_ other: CleaningTier) -> CleaningTier {
        func caution(_ tier: CleaningTier) -> Int {
            switch tier {
            case .recommended: 0
            case .reviewRequired: 1
            case .advanced: 2
            case .protected: 3
            }
        }
        return caution(other) > caution(self) ? other : self
    }
}

/// Category IDs that are never preselected and should read as advanced operations.
public enum CleaningTierCatalog: Sendable {
    public static let advancedCategories: Set<String> = [
        CleanupCatalog.systemCaches.id,
        CleanupCatalog.systemLogs.id,
        CleanupCatalog.trashBins.id,
        CleanupCatalog.iosBackups.id,
        CleanupCatalog.aiModels.id,
        CleanupCatalog.projectDependencies.id,
        CleanupCatalog.packageCaches.id,
        CleanupCatalog.simulatorCaches.id,
        CleanupCatalog.xcodeArchives.id,
        CleanupCatalog.deviceSupport.id,
    ]

    /// Smart Care prefixes Cleanup's category IDs with `cleanup.`.
    private static let allAdvancedCategories: Set<String> =
        advancedCategories.union(advancedCategories.map { "cleanup.\($0)" })

    public static func isAdvanced(_ category: String) -> Bool {
        allAdvancedCategories.contains(category)
    }
}

public enum CleaningTierClassifier: Sendable {
    /// Pure classification from what the scan recorded; safe to call while rendering.
    /// `quitOwnerFirst` only says that an owner matters: it changes the tier when that owner is actually open.
    /// - Parameter activity: Why the path is in active use (`WorkInProgress`), if known.
    /// - Parameter categoryActionable: False when the whole category is list-only.
    /// - Parameter openApps: Bundle IDs of apps running now, when known.
    /// - Parameter block: What the check before moving found.
    public static func tier(
        for item: ScanItem,
        activity: String? = nil,
        categoryActionable: Bool = true,
        openApps: Set<String>? = nil,
        block: TrashBlock? = nil
    ) -> CleaningTier {
        guard item.canTrash, categoryActionable else { return .protected }
        var result: CleaningTier
        if CleaningTierCatalog.isAdvanced(item.category) {
            result = .advanced
        } else if activity != nil || item.scanActivity != nil || item.activityReason != nil || ownerIsOpen(item, openApps: openApps) {
            result = .reviewRequired
        } else if item.risk == .review || !item.selected {
            result = .reviewRequired
        } else {
            result = .recommended
        }
        if let merged = item.mergedCleaningTier { result = result.combining(merged) }
        if let block {
            switch block {
            case .protectedByMacOS, .guarded:
                return .protected
            case .needsAdministrator:
                result = result.combining(.advanced)
            case .gone, .locked, .needsOwnerWrite, .needsFullDiskAccess, .inUse, .failed:
                result = result.combining(.reviewRequired)
            }
        }
        return result
    }

    public static func tier(
        for item: ScanItem,
        work: WorkSignals,
        categoryActionable: Bool = true,
        openApps: Set<String>? = nil,
        block: TrashBlock? = nil
    ) -> CleaningTier {
        let activity = work.isEmpty ? nil : work.activity(for: item)
        return tier(for: item, activity: activity, categoryActionable: categoryActionable,
                    openApps: openApps, block: block)
    }

    /// Also checks the path on disk. Call off the main thread; the move itself checks again.
    public static func tier(
        for item: ScanItem,
        pathGuard: PathGuard,
        categoryActionable: Bool = true
    ) -> CleaningTier {
        let base = tier(for: item, categoryActionable: categoryActionable)
        guard base != .protected else { return .protected }
        do {
            try pathGuard.validate(item.url, within: item.allowedRoot, checkDescendants: false)
            return base
        } catch .notFound {
            return base.combining(.reviewRequired)
        } catch {
            return .protected
        }
    }

    /// Storage Atlas lists personal files and never preselects them.
    public static func tier(spaceProtection: SpaceLensPolicy.Protection?) -> CleaningTier {
        spaceProtection == nil ? .reviewRequired : .protected
    }

    public static func explanation(for item: ScanItem, tier: CleaningTier) -> String {
        if tier != .protected, let activity = item.scanActivity ?? item.activityReason {
            return "\(tier.explanation) \(activity)."
        }
        return tier.explanation
    }

    private static func ownerIsOpen(_ item: ScanItem, openApps: Set<String>?) -> Bool {
        guard item.quitOwnerFirst else { return false }
        guard let owner = item.ownerBundleID else { return true }
        guard let openApps, !openApps.isEmpty else { return false }
        let folded = owner.lowercased()
        return openApps.contains { $0.lowercased() == folded }
    }
}

extension ScanItem {
    public var cleaningTier: CleaningTier { CleaningTierClassifier.tier(for: self) }

    /// Only recommended items that the scan preselected start out selected.
    public var isPreselected: Bool { selected && cleaningTier == .recommended }
}

extension CategoryResult {
    public func cleaningTier(of item: ScanItem) -> CleaningTier {
        CleaningTierClassifier.tier(for: item, categoryActionable: info.actionable)
    }
}

extension ModuleResult {
    /// Initial selection across every category, excluding list-only categories.
    public var preselectedIDs: Set<String> {
        var ids = Set<String>()
        for category in categories where category.info.actionable {
            for item in category.items where item.isPreselected { ids.insert(item.id) }
        }
        return ids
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