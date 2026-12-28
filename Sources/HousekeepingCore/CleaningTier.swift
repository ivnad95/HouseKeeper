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
    ]
}

public enum CleaningTierClassifier: Sendable {
    /// - Parameter activity: Why the path is in active use (`WorkInProgress`), if known.
    /// - Parameter categoryActionable: False when the whole category is list-only.
    public static func tier(
        for item: ScanItem,
        activity: String? = nil,
        categoryActionable: Bool = true
    ) -> CleaningTier {
        guard item.canTrash, categoryActionable else { return .protected }
        if activity != nil || item.quitOwnerFirst { return .reviewRequired }
        if CleaningTierCatalog.advancedCategories.contains(item.category) { return .advanced }
        if item.risk == .review { return .reviewRequired }
        return .recommended
    }

    public static func tier(
        for item: ScanItem,
        work: WorkSignals,
        categoryActionable: Bool = true
    ) -> CleaningTier {
        tier(for: item, activity: work.activity(for: item.url.path), categoryActionable: categoryActionable)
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