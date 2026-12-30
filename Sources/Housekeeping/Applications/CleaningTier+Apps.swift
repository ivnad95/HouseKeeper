import HousekeepingCore

/// Classification for display in the uninstaller. It never changes a selection: apps are never preselected, and
/// components follow `UninstallPlan.recommendedSelection`, which only picks what reads as Recommended here.
extension AppRecord {
    var cleaningTier: CleaningTier {
        if !canUninstall { return .protected }
        return needsOwnerRights ? .advanced : .reviewRequired
    }
}

extension AppComponent {
    /// Nil for rows that are information only (the Dock tile): there's nothing to remove.
    func cleaningTier(of app: AppRecord) -> CleaningTier? {
        if !app.canUninstall { return .protected }
        if kind == .binaries { return app.cleaningTier }
        if packageID != nil { return .advanced } // forgetting a receipt needs administrator rights and has no Undo
        guard url != nil else { return nil }
        guard canTrash else { return .protected }
        return risk == .review ? .reviewRequired : .recommended
    }
}
