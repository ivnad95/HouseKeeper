import Foundation

public struct PerformanceReport: Sendable {
    public var estimates: MaintenanceEstimates
    public var launchItems: LaunchItemsReport
    public let startedAt: Date
    public let finishedAt: Date
}

/// Read-only Performance scan: maintenance estimates and launchd items, concurrently.
/// Login items are read separately (`LoginItemsReader`), because sfltool alone takes ~2 s.
public struct PerformanceScanner: Sendable {
    public let roots: Roots
    public let runner: any CommandRunning
    public let ignore: [IgnoreRule]
    /// Reports each check to `progress` as it finishes. Off when the progress is shared (System Overview).
    public var reportsSteps = false

    public init(roots: Roots, runner: any CommandRunning, ignore: [IgnoreRule] = []) {
        self.roots = roots
        self.runner = runner
        self.ignore = ignore
    }

    public func scan(progress: ScanProgress = ScanProgress()) async -> PerformanceReport {
        let started = Date()
        let roots = roots
        let runner = runner
        progress.record(path: roots.path("/Library/LaunchDaemons").path, items: 0)
        let steps = reportsSteps ? progress : nil
        steps?.beginSteps(Self.steps)
        steps?.startCategory("maintenance")
        steps?.startCategory("apps")
        async let estimates = estimateMaintenance(steps)
        let apps = await runBlocking { AppIndex.scan(roots) }
        steps?.finishStep("apps", items: apps.apps.count)
        steps?.startCategory("background")
        progress.record(path: roots.home("Library/LaunchAgents").path, items: apps.apps.count)
        let launch = await LaunchItemScanner(roots: roots, runner: runner, ignore: ignore).scan(apps: apps)
        steps?.finishStep("background", items: launch.items.count)
        progress.record(path: roots.home("Library/Mail").path, items: launch.items.count)
        return PerformanceReport(estimates: await estimates, launchItems: launch, startedAt: started, finishedAt: Date())
    }

    static let steps = [
        ScanCategoryStatus(step: "maintenance", title: "Maintenance tasks", symbol: "wrench.and.screwdriver", unit: ("task", "tasks")),
        ScanCategoryStatus(step: "apps", title: "Installed apps", symbol: "app.badge", unit: ("app", "apps")),
        ScanCategoryStatus(step: "background", title: "Background items", symbol: "gearshape.2", unit: ("item", "items")),
    ]

    private func estimateMaintenance(_ steps: ScanProgress?) async -> MaintenanceEstimates {
        let estimates = await MaintenancePlanner.estimates(roots: roots, runner: runner)
        steps?.finishStep("maintenance", items: MaintenanceTaskID.allCases.count)
        return estimates
    }
}
