import Foundation

public struct ProtectionReport: Sendable {
    public var browsers: [BrowserReport]
    public var recentItems: RecentItemsReport
    public var wifi: WiFiReport
    public var permissions: PermissionsReport
    public let startedAt: Date
    public let finishedAt: Date

    public var traces: [PrivacyTrace] { browsers.flatMap(\.traces) }
    public var needsFullDiskAccess: Bool {
        browsers.contains(where: \.needsFullDiskAccess) || recentItems.needsFullDiskAccess || permissions.needsFullDiskAccess
    }
}

/// Read-only Protection scan: browser traces, recent-items lists, saved Wi-Fi networks and
/// app permissions, concurrently.
public struct ProtectionScanner: Sendable {
    public let roots: Roots
    public let runner: any CommandRunning
    public let ignore: [IgnoreRule]
    public let wifiSecurities: @Sendable (String) -> [Int]?
    /// Reports each check to `progress` as it finishes. Off when the progress is shared (System Overview).
    public var reportsSteps = false

    public init(roots: Roots, runner: any CommandRunning, ignore: [IgnoreRule] = [],
                wifiSecurities: @escaping @Sendable (String) -> [Int]? = WiFiScanner.coreWLANSecurities) {
        self.roots = roots
        self.runner = runner
        self.ignore = ignore
        self.wifiSecurities = wifiSecurities
    }

    public func scan(progress: ScanProgress = ScanProgress()) async -> ProtectionReport {
        let started = Date()
        let roots = roots
        let ignore = ignore
        progress.record(path: roots.home("Library/Safari").path, items: 0)
        let steps = reportsSteps ? progress : nil
        steps?.beginSteps(Self.steps)
        for step in Self.steps { steps?.startCategory(step.id) } // all four run at once
        async let browsers = runBlocking {
            let found = BrowserTraceBuilder(roots: roots).reports()
            steps?.finishStep("browsers", items: found.reduce(0) { $0 + $1.traces.count },
                              needsPermission: found.contains(where: \.needsFullDiskAccess))
            return found
        }
        async let recent = runBlocking {
            let found = RecentItemsScanner.scan(roots: roots)
            steps?.finishStep("recent", items: found.lists.count, needsPermission: found.needsFullDiskAccess)
            return found
        }
        async let wifi = scanWiFi(steps)
        async let permissions = runBlocking {
            let found = TCCReader.report(roots: roots, apps: AppIndex.scan(roots))
            steps?.finishStep("permissions", items: found.apps.count, needsPermission: found.needsFullDiskAccess)
            return found
        }
        var reports = await browsers
        progress.record(path: roots.home("Library/Application Support/com.apple.sharedfilelist").path, items: reports.count)
        for index in reports.indices {
            reports[index].traces.removeAll { trace in
                trace.files.contains { ignore.excludes(module: .protection, path: $0.url.path, ownerBundleID: nil) }
            }
        }
        let recentReport = await recent
        progress.record(path: roots.path("/Library/Application Support/com.apple.TCC").path, items: recentReport.lists.count)
        return ProtectionReport(browsers: reports, recentItems: recentReport, wifi: await wifi,
                                permissions: await permissions, startedAt: started, finishedAt: Date())
    }

    static let steps = [
        ScanCategoryStatus(step: "browsers", title: "Browser traces", symbol: "globe", unit: ("trace", "traces")),
        ScanCategoryStatus(step: "recent", title: "Recent items", symbol: "clock.arrow.circlepath", unit: ("list", "lists")),
        ScanCategoryStatus(step: "wifi", title: "Wi-Fi networks", symbol: "wifi", unit: ("network", "networks")),
        ScanCategoryStatus(step: "permissions", title: "App permissions", symbol: "hand.raised", unit: ("app", "apps")),
    ]

    private func scanWiFi(_ steps: ScanProgress?) async -> WiFiReport {
        let found = await WiFiScanner(roots: roots, runner: runner, securities: wifiSecurities).scan()
        steps?.finishStep("wifi", items: found.networks.count)
        return found
    }
}

/// Moves selected privacy traces and recent-items lists to the Trash. Files of a browser that
/// is running are never touched (it could rewrite or corrupt them); passwords never move.
public enum PrivacyCleaner {
    public struct Plan: Sendable {
        public var traces: [PrivacyTrace] = []
        public var recent: [RecentList] = []
        /// Selected traces held back because their browser is open.
        public var blocked: [BrowserID: [PrivacyTrace]] = [:]

        public var requests: [TrashRequest] { traces.flatMap(\.files) + recent.flatMap(\.files) }
        public var bytes: Int64 { traces.reduce(0) { $0 + $1.bytes } + recent.reduce(0) { $0 + $1.bytes } }
        public var count: Int { traces.count + recent.count }

        public init() {}
    }

    /// Splits a selection into what can go now and what waits for a browser to quit.
    /// Non-removable rows (saved passwords, shared databases) are dropped here as well.
    public static func plan(traces: [PrivacyTrace], recent: [RecentList], runningBundleIDs: Set<String>,
                            skipping: Set<BrowserID> = []) -> Plan {
        let running = BrowserCatalog.running(in: runningBundleIDs)
        var plan = Plan()
        for trace in traces where trace.canSelect && !trace.kinds.contains(.passwords) && !skipping.contains(trace.browser) {
            if running.contains(trace.browser) {
                plan.blocked[trace.browser, default: []].append(trace)
            } else {
                plan.traces.append(trace)
            }
        }
        plan.recent = recent.filter(\.canSelect)
        return plan
    }

    /// Re-checks running browsers right before moving anything (the user may have reopened one).
    public static func moveToTrash(_ plan: Plan, trash: TrashService, confirmed: UserConfirmation,
                                   runningBundleIDs: Set<String>) -> (outcome: TrashOutcome, blocked: [BrowserID: [PrivacyTrace]]) {
        let fresh = self.plan(traces: plan.traces, recent: plan.recent, runningBundleIDs: runningBundleIDs)
        var blocked = plan.blocked
        for (browser, traces) in fresh.blocked { blocked[browser, default: []] += traces }
        return (trash.moveToTrash(fresh.requests, module: .protection), blocked)
    }
}
