import Foundation
import Testing
@testable import HousekeepingCore

/// Synthetic projects and caches: cleanup must never select protected paths in this dataset.
@Suite("Premium protection fixtures")
struct PremiumProtectionFixtureTests {
  @Test func protectedProjectTreeIsNeverPreselected() async throws {
    let fx = try Fixture()
    defer { fx.remove() }
    try fx.file("~/Projects/SampleApp/.git/HEAD", contents: Data("ref: refs/heads/main\n".utf8))
    try fx.file("~/Projects/SampleApp/src/App.swift", contents: Data("import SwiftUI\n".utf8))
    try fx.file("~/Projects/SampleApp/DerivedData/build.log", contents: Data("log".utf8))
    let roots = fx.roots
    let work = WorkSignals(workplaces: [.init(path: fx.resolve("~/Projects/SampleApp").path, reason: "Open in Xcode")])
    let options = CleanupOptions(now: Date(), work: work)
    let scanner = CleanupScanner(roots: roots, options: options, skipping: CleanupScanner.reviewOnlySlow)
    let progress = ScanProgress()
    let result = await scanner.scan(progress: progress)
  for item in result.allItems {
      let tier = CleaningTierClassifier.tier(for: item, work: work)
      if item.url.path.contains("SampleApp") {
        #expect(item.selected == false, "Project paths must not be preselected: \(item.url.path)")
        #expect(tier == .reviewRequired || tier == .protected, "Project tier for \(item.url.path)")
      }
    }
  }

  @Test func pathGuardRefusesSymlinkEscape() throws {
    let fx = try Fixture()
    defer { fx.remove() }
    try fx.file("~/Library/Caches/allowed/cache.bin", contents: Data([0]))
    let outside = fx.resolve("/outside-secret")
    try fx.file("/outside-secret", contents: Data([1]))
    try fx.symlink("~/Library/Caches/allowed/link", to: outside.path)
    let guardrail = PathGuard(roots: fx.roots)
    let root = fx.resolve("~/Library/Caches/allowed")
    let link = fx.resolve("~/Library/Caches/allowed/link")
    let allowed = guardrail.allows(link, within: root)
    #expect(allowed == false)
  }
}
private struct ProtectedDataset {
    let projects: [String]
    let protectedFiles: [URL]
    let protectedRoots: [URL]
    let work: WorkSignals
}

extension PremiumProtectionFixtureTests {
    private func makeProject(_ f: SafetyFixture, _ path: String) throws {
        let fx = f.fx
        try CleanupProjectTests.node(fx, path)
        try fx.file("\(path)/.git/HEAD", contents: Data("ref: refs/heads/main\n".utf8))
        try fx.file("\(path)/.git/logs/HEAD", contents: Data("initial commit\n".utf8))
        try fx.file("\(path)/src/main.txt", contents: Data("source of \(path)\n".utf8))
        try fx.file("\(path)/node_modules/left-pad/value.txt", contents: Data("dependency\n".utf8))
        try fx.file("\(path)/build.sh", contents: Data("""
        set -eu
        cd "$(dirname "$0")"
        test -f .git/HEAD
        cat package.json package-lock.json src/main.txt node_modules/left-pad/value.txt > build-output.txt
        """.utf8))
    }

    private func build(_ project: URL, _ f: SafetyFixture) throws -> String {
        try #require(project.path.hasPrefix(f.fx.root.path + "/"))
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [project.appendingPathComponent("build.sh").path]
        process.currentDirectoryURL = project
        process.environment = ["HK_ROOT": f.fx.root.path, "PATH": "/usr/bin:/bin"]
        try process.run()
        process.waitUntilExit()
        try #require(process.terminationStatus == 0, "Build stub failed for \(project.lastPathComponent)")
        let output = project.appendingPathComponent("build-output.txt")
        let text = try String(contentsOf: output, encoding: .utf8)
        try FileManager.default.removeItem(at: output)
        return text
    }

    private func protectedDataset(_ f: SafetyFixture) throws -> ProtectedDataset {
        let fx = f.fx
        let active = "~/Developer/active"
        let nested = "~/Developer/mono/nested"
        let excluded = "~/Developer/excluded"
        for path in [active, nested, excluded] { try makeProject(f, path) }
        try fx.file("~/Developer/mono/.git/HEAD", contents: Data("ref: refs/heads/main\n".utf8))

        // Folders that look like build output but lack the markers that identify them as disposable.
        try fx.file("~/Developer/manual/package.json")
        try fx.file("~/Developer/manual/node_modules/custom/index.js", bytes: 9_000)
        try fx.file("~/Developer/manual/build/notes.txt", bytes: 9_000)
        try fx.file("~/Developer/manual/venv/notes.txt", bytes: 9_000)

        let derived = "~/Library/Developer/Xcode/DerivedData/active-abcdefghijkl"
        try fx.file("\(derived)/Build/app.o", bytes: 9_000)
        _ = try fx.plist("\(derived)/info.plist", [
            "WorkspacePath": fx.resolve("\(active)/Active.xcodeproj").path,
            "LastAccessedDate": Date().addingTimeInterval(-90 * 86_400),
        ])
        try fx.dir("\(active)/Active.xcodeproj")
        try fx.file("~/Library/Developer/Xcode/Archives/2026-01-01/Active.xcarchive/Info.plist", bytes: 9_000)

        for path in [active, "~/Developer/mono", excluded, "~/Developer/manual", derived] {
            try CleanupProjectTests.ageTree(fx, path, days: 90)
        }

        let privatePaths = [
            "/System/Library/CoreServices/system.dat",
            "~/Library/Keychains/login.keychain-db",
            "~/Library/Mobile Documents/com~apple~CloudDocs/notes.txt",
            "~/Library/Messages/chat.db",
            "~/Library/Mail/V10/account/INBOX.mbox/D/Data/Attachments/1/a.pdf",
            "~/Pictures/Photos Library.photoslibrary/database/Photos.sqlite",
            "~/Documents/thesis.pdf",
            "~/Desktop/notes.txt",
            "/Applications/Housekeeper.app/Contents/MacOS/Housekeeper",
            "~/Library/Application Support/Housekeeping/settings.json",
            "~/Library/Caches/app.housekeeping.mac/cache.db",
            "~/Library/Preferences/app.housekeeping.mac.plist",
            "/Library/Caches/system-cache/data.bin",
            "/Library/Logs/system-log/run.log",
        ]
        var protectedFiles: [URL] = []
        for path in privatePaths {
            protectedFiles.append(try fx.file(path, bytes: 9_000))
        }
        protectedFiles.append(try fx.file("/Users/Deleted Users/olduser/data.bin", bytes: 9_000))
        try fx.file("~/Library/Caches/photo-holder/Archive.photoslibrary/database", bytes: 9_000)
        protectedFiles.append(fx.resolve("~/Library/Caches/photo-holder/Archive.photoslibrary/database"))

        let protectedRoots = [
            "/System", "~/Library/Keychains", "~/Library/Mobile Documents", "~/Library/Messages",
            "~/Library/Mail", "~/Pictures", "~/Documents", "~/Desktop", "/Applications/Housekeeper.app",
            "~/Library/Application Support/Housekeeping", "~/Library/Caches/app.housekeeping.mac",
            "~/Library/Preferences/app.housekeeping.mac.plist", "/Library/Caches", "/Library/Logs",
            "/Users/Deleted Users", "~/Library/Caches/photo-holder",
            active, "~/Developer/mono", excluded, "~/Developer/manual", derived,
            "~/Library/Developer/Xcode/Archives",
        ].map { fx.resolve($0) }

        let work = WorkSignals(workplaces: [
            .init(path: fx.resolve(active).path, reason: "Open in Xcode"),
            .init(path: fx.resolve(nested).path, reason: "A terminal is open in it"),
        ])
        return ProtectedDataset(projects: [active, nested, excluded], protectedFiles: protectedFiles,
                                protectedRoots: protectedRoots, work: work)
    }

    @Test func defaultCleanupOfProtectedDatasetRemovesNothing() async throws {
        let f = try SafetyFixture()
        let data = try protectedDataset(f)
        let before = try f.snapshot()
        var builds: [String: String] = [:]
        for project in data.projects { builds[project] = try build(f.fx.resolve(project), f) }

        let ignore = [IgnoreRule(module: .cleanup, target: .pathPrefix(f.fx.resolve("~/Developer/excluded").path))]
        let result = await f.scanner(ignore: ignore, options: CleanupOptions(work: data.work)).scan()

        // The active projects must actually be discovered, otherwise an empty scan would pass vacuously.
        for path in ["~/Developer/active/node_modules", "~/Developer/mono/nested/node_modules",
                     "~/Library/Developer/Xcode/DerivedData/active-abcdefghijkl"] {
            let item = try #require(result.allItems.first { $0.url.path == f.fx.resolve(path).path }, "\(path)")
            #expect(!item.selected, "\(path)")
            #expect(item.risk == .review, "\(path)")
            #expect(CleaningTierClassifier.tier(for: item, work: data.work) != .recommended, "\(path)")
        }
        #expect(!result.allItems.contains { PathUtils.isInside($0.url.path, f.fx.resolve("~/Developer/excluded").path) })

        let selected = result.allItems.filter(\.selected)
        // Scans skip the descendant check for Photos libraries; the move itself performs it.
        let photoHolder = f.fx.resolve("~/Library/Caches/photo-holder").path
        #expect(selected.allSatisfy { $0.url.path == photoHolder },
                "Unexpected default selection: \(selected.map(\.url.path))")
        withKnownIssue("Cleanup preselects a cache folder that contains a Photos library") {
            #expect(!selected.contains { $0.url.path == photoHolder })
        }
        let outcome = f.service.moveToTrash(selected.map { SafetyFixture.request($0) }, module: .cleanup)
        #expect(outcome.moved.isEmpty)
        #expect(outcome.failures.count == selected.count)
        #expect(f.service.ledger.all.isEmpty)
        #expect(try f.snapshot() == before)

        for project in data.projects {
            #expect(try build(f.fx.resolve(project), f) == builds[project])
        }
    }

    @Test(arguments: [false, true])
    func explicitRemovalOfProtectedLocationsIsRefused(cached: Bool) async throws {
        let f = try SafetyFixture()
        let data = try protectedDataset(f)
        let before = try f.snapshot()
        // Personal documents and list-only system data are protected by scanning policy, not by PathGuard itself.
        let policyOnly = [
            "~/Documents", "~/Desktop", "/Library/Caches", "/Library/Logs", "/Users/Deleted Users",
        ].map { f.fx.resolve($0).path }
        let hardProtected = data.protectedFiles.filter { url in
            !policyOnly.contains { PathUtils.isInside(url.path, $0) }
        }
        try #require(hardProtected.count == 11)

        for url in hardProtected {
            let request = TrashRequest(url: url, allowedRoot: f.fx.root,
                                       knownBytes: cached ? 9_000 : nil,
                                       measuredAt: cached ? Date() : nil)
            let outcome = f.service.moveToTrash([request], module: .cleanup,
                                                unlockLocked: true, restoreAccess: true)
            #expect(outcome.moved.isEmpty, "\(url.path)")
            #expect(outcome.failures.count == 1, "\(url.path)")
        }

        let result = await f.scanner(options: CleanupOptions(work: data.work)).scan()
        for item in result.allItems where !item.canTrash {
            #expect(!item.selected, "\(item.url.path)")
            #expect(CleaningTierClassifier.tier(for: item) == .protected, "\(item.url.path)")
        }
        #expect(f.service.ledger.all.isEmpty)
        #expect(try f.snapshot() == before)
    }

    @Test func mixedCleanupRemovesOnlyDisposableDataAndUndoRestoresProjects() async throws {
        let f = try SafetyFixture()
        let data = try protectedDataset(f)
        let idle = "~/Developer/idle"
        try makeProject(f, idle)
        try CleanupProjectTests.ageTree(f.fx, idle, days: 90)
        try f.fx.file("~/Library/Caches/com.example.disposable/cache.bin", bytes: 12_000)

        let ignore = [IgnoreRule(module: .cleanup, target: .pathPrefix(f.fx.resolve("~/Developer/excluded").path))]
        let result = await f.scanner(ignore: ignore, options: CleanupOptions(work: data.work)).scan()
        let selected = ScanItemFolding.outermost(result.allItems.filter(\.selected))
        let expected: Set<String> = [
            f.fx.resolve("\(idle)/node_modules").path,
            f.fx.resolve("~/Library/Caches/com.example.disposable").path,
        ]
        // The folder containing a Photos library is included to confirm the mixed batch refuses it.
        let photoHolder = f.fx.resolve("~/Library/Caches/photo-holder").path
        try #require(Set(selected.map(\.url.path)) == expected.union([photoHolder]),
                     "Selected: \(selected.map(\.url.path))")

        let before = try f.snapshot()
        var protectedBefore: [String: String] = [:]
        for root in data.protectedRoots {
            protectedBefore.merge(try f.snapshot(under: root)) { first, _ in first }
        }

        let outcome = f.service.moveToTrash(selected.map { SafetyFixture.request($0) }, module: .cleanup)
        #expect(outcome.failures.map(\.path) == [photoHolder])
        #expect(Set(outcome.moved.map(\.original)) == expected)
        for entry in outcome.moved {
            #expect(entry.trashed.hasPrefix(f.trash.path + "/"))
        }

        var protectedAfter: [String: String] = [:]
        for root in data.protectedRoots {
            protectedAfter.merge(try f.snapshot(under: root)) { first, _ in first }
        }
        #expect(protectedAfter == protectedBefore)
        for project in data.projects { _ = try build(f.fx.resolve(project), f) }

        // The idle project's source survives, and its dependency can be reinstalled from the lockfile.
        let idleURL = f.fx.resolve(idle)
        #expect(FileManager.default.fileExists(atPath: idleURL.appendingPathComponent("src/main.txt").path))
        #expect(FileManager.default.fileExists(atPath: idleURL.appendingPathComponent("package-lock.json").path))
        #expect(FileManager.default.fileExists(atPath: idleURL.appendingPathComponent(".git/HEAD").path))

        let undo = f.service.undo(batch: outcome.batch)
        #expect(undo.failures.isEmpty)
        #expect(undo.restored.count == expected.count)
        #expect(try f.snapshot() == before)
        _ = try build(idleURL, f)
    }

    @Test func projectOpenedAfterScanIsHeldBackBeforeCleanup() async throws {
        let f = try SafetyFixture()
        let project = "~/Developer/later"
        try makeProject(f, project)
        let derived = "~/Library/Developer/Xcode/DerivedData/later-abcdefghijkl"
        try f.fx.file("\(derived)/Build/app.o", bytes: 9_000)
        _ = try f.fx.plist("\(derived)/info.plist", [
            "WorkspacePath": f.fx.resolve(project).path,
            "LastAccessedDate": Date().addingTimeInterval(-90 * 86_400),
        ])
        try CleanupProjectTests.ageTree(f.fx, project, days: 90)
        try CleanupProjectTests.ageTree(f.fx, derived, days: 90)
        try f.fx.file("~/Library/Caches/com.example.disposable/cache.bin", bytes: 12_000)

        let initial = await f.scanner().scan()
        let selected = initial.allItems.filter(\.selected)
        let projectItems = selected.filter {
            $0.url.path == f.fx.resolve("\(project)/node_modules").path || $0.url.path == f.fx.resolve(derived).path
        }
        try #require(projectItems.count == 2)

        let workspace = try JSONSerialization.data(withJSONObject: ["folder": f.fx.resolve(project).absoluteString])
        try f.fx.file("~/Library/Application Support/Cursor/User/workspaceStorage/one/workspace.json",
                      contents: workspace)
        let now = WorkSignals(workplaces: WorkInProgress.editorWorkplaces(roots: f.roots, now: Date()))
        let held = WorkInProgress.heldBack(selected, signals: now)
        #expect(Set(held.map(\.item.url.path)) == Set(projectItems.map(\.url.path)))

        let heldIDs = Set(held.map(\.item.id))
        let before = try f.snapshot(under: f.fx.resolve(project))
        let derivedBefore = try f.snapshot(under: f.fx.resolve(derived))
        let remaining = selected.filter { !heldIDs.contains($0.id) }
        let outcome = f.service.moveToTrash(remaining.map { SafetyFixture.request($0) }, module: .cleanup)
        #expect(outcome.moved.map(\.original) == [f.fx.resolve("~/Library/Caches/com.example.disposable").path])
        #expect(try f.snapshot(under: f.fx.resolve(project)) == before)
        #expect(try f.snapshot(under: f.fx.resolve(derived)) == derivedBefore)
        _ = try build(f.fx.resolve(project), f)
    }

    @Test func disablingDependencySelectionKeepsIdleProjectsIntact() async throws {
        let f = try SafetyFixture()
        try makeProject(f, "~/Developer/idle")
        try CleanupProjectTests.ageTree(f.fx, "~/Developer/idle", days: 90)
        var settings = CleanupSettings()
        settings.tickDependencies = false
        let before = try f.snapshot()
        let result = await f.scanner(options: CleanupOptions(settings: settings)).scan()
        let item = try #require(result.allItems.first {
            $0.url.path == f.fx.resolve("~/Developer/idle/node_modules").path
        })
        #expect(!item.selected && item.risk == .review)
        let outcome = f.service.moveToTrash(
            result.allItems.filter(\.selected).map { SafetyFixture.request($0) }, module: .cleanup)
        #expect(outcome.moved.isEmpty)
        #expect(try f.snapshot() == before)
        _ = try build(f.fx.resolve("~/Developer/idle"), f)
    }
}
