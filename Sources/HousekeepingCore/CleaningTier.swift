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

/// Describes an item for display. Classification never changes selection or authorises a removal.
public enum CleaningTierClassifier: Sendable {
    /// Pure classification from what the scan recorded; safe to call while rendering.
    /// The most cautious reason wins: protected, then advanced, then review. An advanced category stays advanced
    /// when it also needs Full Disk Access, because granting access doesn't make its items safe to remove.
    /// `quitOwnerFirst` only says that an owner matters: it changes the tier when that owner is actually open.
    /// - Parameter activity: Why the path is in active use (`WorkInProgress`), if known.
    /// - Parameter categoryActionable: False when the whole category is list-only.
    /// - Parameter pathError: A previous `PathGuard` refusal. Any refusal makes the item protected.
    /// - Parameter ambiguous: The item's project or owner is uncertain.
    /// - Parameter openApps: Bundle IDs of apps running now, when known.
    /// - Parameter block: What the check before moving found.
    public static func tier(
        for item: ScanItem,
        activity: String? = nil,
        categoryActionable: Bool = true,
        permission: PermissionNeed? = nil,
        pathError: PathGuardError? = nil,
        ambiguous: Bool = false,
        openApps: Set<String>? = nil,
        block: TrashBlock? = nil
    ) -> CleaningTier {
        guard item.canTrash, categoryActionable, pathError == nil else { return .protected }
        var result: CleaningTier
        if CleaningTierCatalog.isAdvanced(item.category) || permission == .administrator {
            result = .advanced
        } else if activity != nil || item.scanActivity != nil || item.activityReason != nil || ownerIsOpen(item, openApps: openApps) {
            result = .reviewRequired
        } else if item.risk == .review || !item.selected || ambiguous || permission == .fullDiskAccess {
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
        permission: PermissionNeed? = nil,
        pathError: PathGuardError? = nil,
        ambiguous: Bool = false,
        openApps: Set<String>? = nil,
        block: TrashBlock? = nil
    ) -> CleaningTier {
        tier(for: item, activity: activity(for: item, work: work), categoryActionable: categoryActionable,
             permission: permission, pathError: pathError, ambiguous: ambiguous, openApps: openApps, block: block)
    }

    /// The same classification for every view that shows a category's items.
    public static func tier(for item: ScanItem, category: CategoryResult?, work: WorkSignals,
                            openApps: Set<String>? = nil, block: TrashBlock? = nil) -> CleaningTier {
        let result = tier(for: item, work: work, categoryActionable: category?.info.actionable ?? true,
                          permission: category?.needsPermission, openApps: openApps, block: block)
        if result == .recommended || result == .reviewRequired, let category,
           CleaningTierCatalog.isAdvanced(category.id) {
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
        work.activity(for: item)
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
        CleaningTierClassifier.tier(for: item, category: self, work: WorkSignals())
    }
}

extension ModuleResult {
    /// Initial selection across every category. An item starts selected only when every category that lists it
    /// recommends it, and a folder only when no more cautious item is listed inside it: moving it takes both.
    public var preselectedIDs: Set<String> {
        var ids = Set<String>()
        var cautious: [String] = []
        for category in categories {
            for item in category.items {
                if item.selected, category.cleaningTier(of: item) == .recommended {
                    ids.insert(item.id)
                } else {
                    cautious.append(item.id)
                }
            }
        }
        for path in cautious where !ids.isEmpty {
            ids.remove(path)
            var end = path.utf8.lastIndex(of: 0x2F)
            while let slash = end, slash > path.utf8.startIndex {
                let folder = path[..<slash]
                ids.remove(String(folder))
                end = folder.utf8.lastIndex(of: 0x2F)
            }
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
        let memo = ProtectionScanMemo()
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
                _ = try pathGuard.validate(item.url, withinReal: root, checkDescendants: false, memo: memo)
            } catch {
                refusals[key] = error
            }
        }
    }

    public func tier(for item: ScanItem, category: CategoryResult?, work: WorkSignals,
                     openApps: Set<String>? = nil, block: TrashBlock? = nil) -> CleaningTier {
        if refusals[Key(item)] != nil { return .protected }
        return CleaningTierClassifier.tier(for: item, category: category, work: work, openApps: openApps, block: block)
    }
}
