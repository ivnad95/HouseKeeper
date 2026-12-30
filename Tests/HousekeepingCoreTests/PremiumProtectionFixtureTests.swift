import Foundation
import Testing
@testable import HousekeepingCore

/// Synthetic projects and caches: cleanup must never select protected paths in this dataset.
@Suite("Premium protection fixtures")
struct PremiumProtectionFixtureTests {
  @Test func protectedProjectTreeIsNeverPreselected() async throws {
    let fx = try Fixture()
    defer { fx.remove() }
    let project = "~/Projects/SampleApp"
    try CleanupProjectTests.node(fx, project)
    try fx.file("\(project)/.git/HEAD", contents: Data("ref: refs/heads/main\n".utf8))
    try fx.file("\(project)/src/App.swift", contents: Data("import SwiftUI\n".utf8))
    let derived = "~/Library/Developer/Xcode/DerivedData/SampleApp-abcdefghijkl"
    try fx.file("\(derived)/Build/app.o", bytes: 9_000)
    _ = try fx.plist("\(derived)/info.plist", ["WorkspacePath": fx.resolve(project).path])
    for path in [project, derived] { try CleanupProjectTests.ageTree(fx, path, days: 90) }

    let work = WorkSignals(workplaces: [.init(path: fx.resolve(project).path, reason: "Open in Xcode")])
    let scanner = CleanupScanner(roots: fx.roots, options: CleanupOptions(now: Date(), work: work))
    let result = await scanner.scan(progress: ScanProgress())
    let found = result.allItems.filter { $0.url.path.contains("SampleApp") }
    // Without these the checks below would pass on an empty scan.
    let expected = ["\(project)/node_modules", derived].map { fx.resolve($0).path }
    try #require(Set(found.map(\.url.path)).isSuperset(of: expected), "Found: \(found.map(\.url.path))")
    for item in found {
      #expect(!item.selected, "Project paths must not be preselected: \(item.url.path)")
      #expect(CleaningTierClassifier.tier(for: item, work: work) != .recommended, "\(item.url.path)")
    }
    #expect(result.preselectedIDs.isDisjoint(with: found.map(\.id)))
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
    #expect(guardrail.allows(fx.resolve("~/Library/Caches/allowed/cache.bin"), within: root))
    #expect(!guardrail.allows(link, within: root))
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
        // Damaged settings block every removal; use valid settings to exercise the other protections.
        try JSONFile.save(AppSettings(), to: fx.roots.appData.appendingPathComponent("settings.json"))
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
            let expected: CleaningTier = path.hasSuffix("/node_modules") ? .advanced : .reviewRequired
            #expect(!item.isPreselected, "\(path)")
            #expect(CleaningTierClassifier.tier(for: item, work: data.work) == expected, "\(path)")
        }
        #expect(!result.allItems.contains { PathUtils.isInside($0.url.path, f.fx.resolve("~/Developer/excluded").path) })

        let selected = result.allItems.filter(\.selected)
        let photoHolder = f.fx.resolve("~/Library/Caches/photo-holder").path
        #expect(selected.isEmpty, "Unexpected default selection: \(selected.map(\.url.path))")
        #expect(result.preselectedIDs.isEmpty)
        let photos = try #require(result.allItems.first { $0.url.path == photoHolder })
        #expect(!photos.canTrash)
        #expect(photos.cleaningTier == .protected)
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
        let listOnly = result.allItems.filter { !$0.canTrash }
        try #require(listOnly.contains { $0.url.path == f.fx.resolve("~/Library/Caches/photo-holder").path })
        for item in listOnly {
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
        let selected = ScanItemFolding.outermost(result.allItems.filter { $0.selected || $0.isPreselected })
        let idleDependencies = f.fx.resolve("\(idle)/node_modules").path
        let disposable = f.fx.resolve("~/Library/Caches/com.example.disposable").path
        let expected: Set<String> = [idleDependencies, disposable]
        try #require(Set(selected.map(\.url.path)) == [disposable],
                     "Selected: \(selected.map(\.url.path))")
        let manual = try #require(result.allItems.first { $0.url.path == idleDependencies })
        #expect(manual.canTrash && !manual.selected)
        #expect(manual.cleaningTier == .advanced)

        // The user explicitly chooses the idle dependencies. Include the Photos holder to confirm the batch refuses it.
        let photoHolder = f.fx.resolve("~/Library/Caches/photo-holder").path
        let photos = try #require(result.allItems.first { $0.url.path == photoHolder })

        let before = try f.snapshot()
        var protectedBefore: [String: String] = [:]
        for root in data.protectedRoots {
            protectedBefore.merge(try f.snapshot(under: root)) { first, _ in first }
        }

        let batch = selected + [manual, photos]
        let outcome = f.service.moveToTrash(batch.map { SafetyFixture.request($0) }, module: .cleanup)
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
        let dependency = try #require(initial.allItems.first {
            $0.url.path == f.fx.resolve("\(project)/node_modules").path
        })
        #expect(!dependency.selected && !dependency.isPreselected)
        #expect(dependency.cleaningTier == .advanced)
        // The user manually selects the project's dependencies before opening the project.
        let selected = initial.allItems.filter { $0.selected || $0.id == dependency.id }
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

extension PremiumProtectionFixtureTests {
  @Test func syntheticProjectsPreserveNestedRepositoriesAndMarkedDependencies() async throws {
    let fx = try Fixture(); defer { fx.remove() }
    try ProjectProtectionFixture.plant(fx)
    let result = await CleanupDeveloperTests.scan(fx)
    let blocked = Set(ProjectProtectionFixture.blockedArtefacts.map { fx.resolve($0).path })
    for path in blocked {
      let item = try #require(result.allItems.first { $0.url.path == path }, "Missing protected item: \(path)")
      #expect(!item.canTrash && !item.selected, "\(path)")
      #expect(item.detail?.hasPrefix("Protected:") == true, "\(path)")
    }
    let dependencies = try CleanupDeveloperTests.category(result, CleanupCatalog.projectDependencies)
    #expect(dependencies.items.allSatisfy { !$0.selected && $0.risk == .review })
    for project in [ProjectProtectionFixture.project, ProjectProtectionFixture.project + "/nested"] {
      let item = try #require(dependencies.items.first {
        $0.url.path == fx.resolve(project + "/node_modules").path
      })
      #expect(item.canTrash && !item.selected)
      #expect(item.project == fx.resolve(project).path)
      #expect(item.rebuildHint == "Rebuilds with npm/pnpm/yarn/bun install")
    }

    let service = ProjectProtectionFixture.trash(fx)
    let attempts = ProjectProtectionFixture.blockedArtefacts + ["~/Projects/MarkedApp", "~/Projects/MarkedApp/package.json"]
    for path in attempts {
      let refused = service.moveToTrash([ProjectProtectionFixture.request(fx, path)], module: .myClutter)
      #expect(refused.moved.isEmpty && refused.failures.count == 1, "\(path)")
      if !refused.moved.isEmpty { _ = service.undo(batch: refused.batch) }
    }

    // The user can still choose an unprotected, reproducible dependency folder.
    let chosen = fx.resolve(ProjectProtectionFixture.project + "/node_modules")
    let moved = service.moveToTrash([TrashRequest(url: chosen, allowedRoot: chosen.deletingLastPathComponent())],
                                    module: .cleanup)
    #expect(moved.failures.isEmpty && moved.moved.count == 1)
    for path in ProjectProtectionFixture.protectedPaths {
      #expect(FileManager.default.fileExists(atPath: fx.resolve(path).path), "\(path)")
    }
    for path in ["package.json", "package-lock.json", "SampleApp.xcodeproj", "src/App.swift"] {
      #expect(FileManager.default.fileExists(atPath: fx.resolve(ProjectProtectionFixture.project + "/" + path).path))
    }
    if !moved.moved.isEmpty {
      let undone = service.undo(batch: moved.batch)
      #expect(undone.failures.isEmpty)
    }
  }

  @Test func markersAddedAfterScanningPreventRemoval() async throws {
    let fx = try Fixture(); defer { fx.remove() }
    try CleanupProjectTests.node(fx, "~/Projects/app")
    try CleanupProjectTests.ageTree(fx, "~/Projects", days: 90)
    let before = try CleanupProjectTests.items(await CleanupDeveloperTests.scan(fx), CleanupCatalog.projectDependencies)
    let path = "~/Projects/app/node_modules"
    #expect(before[fx.resolve(path).path]?.canTrash == true)
    try fx.file("~/Projects/app/node_modules/left-pad/DO-NOT-DELETE")
    let service = ProjectProtectionFixture.trash(fx)
    let outcome = service.moveToTrash([ProjectProtectionFixture.request(fx, path)], module: .cleanup)
    #expect(outcome.moved.isEmpty && outcome.failures.count == 1)
    #expect(FileManager.default.fileExists(atPath: fx.resolve(path).path))
    if !outcome.moved.isEmpty { _ = service.undo(batch: outcome.batch) }

    // A marker reached through a symbolic link does not make an unrelated folder protected.
    try fx.file("~/Projects/other/file.bin")
    try fx.symlink("~/Projects/other/link", to: fx.resolve("~/Projects/app/node_modules/left-pad/DO-NOT-DELETE").path)
    let other = fx.resolve("~/Projects/other")
    #expect(throws: Never.self) {
      try PathGuardTests.makeGuard(fx).validate(other, within: other.deletingLastPathComponent())
    }
  }

  @Test func protectedLocationsPersistAndApplyAcrossModules() async throws {
    let fx = try Fixture(); defer { fx.remove() }
    try ProjectProtectionFixture.plant(fx)
    let store = SettingsStore(roots: fx.roots)
    let project = fx.resolve(ProjectProtectionFixture.project).path
    store.update { $0.protectedLocations = [project] }
    #expect(SettingsStore(roots: fx.roots).settings.protectedLocations == [project])

    let service = ProjectProtectionFixture.trash(fx)
    let paths = [
      ProjectProtectionFixture.project,
      ProjectProtectionFixture.project + "/node_modules",
      ProjectProtectionFixture.project + "/src/App.swift",
      ProjectProtectionFixture.derived,
    ]
    for module in [ModuleID.cleanup, .myClutter, .smartCare] {
      for path in paths {
        let outcome = service.moveToTrash([ProjectProtectionFixture.request(fx, path)], module: module)
        #expect(outcome.moved.isEmpty && outcome.failures.count == 1, "\(path)")
        if !outcome.moved.isEmpty { _ = service.undo(batch: outcome.batch) }
      }
    }
    let guardrail = PathGuardTests.makeGuard(fx)
    let parent = fx.resolve("~/Projects")
    #expect(!guardrail.allows(parent, within: fx.home))
    let scan = await CleanupDeveloperTests.scan(fx)
    let inProject = scan.allItems.filter { $0.url.path.hasPrefix(project + "/") }
    try #require(inProject.contains { $0.url.path == project + "/node_modules" })
    #expect(inProject.allSatisfy { !$0.canTrash && !$0.selected })

    store.update { $0.protectedLocations = [] }
    let dependencies = fx.resolve(ProjectProtectionFixture.project + "/node_modules")
    #expect(guardrail.allows(dependencies, within: dependencies.deletingLastPathComponent()))
    let legacy = try JSONFile.decoder.decode(AppSettings.self, from: Data("{}".utf8))
    #expect(legacy.protectedLocations.isEmpty)
  }

  @Test func exclusionsAddedAfterScanningBlockOnlyTheirModule() throws {
    let fx = try Fixture(); defer { fx.remove() }
    try CleanupProjectTests.node(fx, "~/Projects/app")
    try ProjectProtectionFixture.derivedData(fx, ProjectProtectionFixture.derived, workspace: "~/Projects/app")
    let store = SettingsStore(roots: fx.roots)
    store.update {
      $0.ignoreRules = [IgnoreRule(module: .cleanup, target: .pathPrefix(fx.resolve("~/Projects/app").path))]
    }
    let service = ProjectProtectionFixture.trash(fx)
    let paths = ["~/Projects/app/node_modules", ProjectProtectionFixture.derived]
    let outcome = service.moveToTrash(paths.map { ProjectProtectionFixture.request(fx, $0) }, module: .cleanup)
    #expect(outcome.moved.isEmpty && outcome.failures.count == 2)
    #expect(service.exclusionBlock(for: fx.resolve(paths[0]), module: .myClutter) == nil)
    #expect(service.exclusionBlock(for: fx.resolve(paths[0]), module: .smartCare) != nil)
  }

  @Test func damagedSettingsPreventRemoval() throws {
    let fx = try Fixture(); defer { fx.remove() }
    let file = try fx.file("~/Library/Caches/example/cache.bin")
    try JSONFile.save(AppSettings(), to: fx.roots.appData.appendingPathComponent("settings.json"))
    let guardrail = PathGuardTests.makeGuard(fx)
    #expect(guardrail.allows(file, within: file.deletingLastPathComponent()))
    try Data("damaged".utf8).write(to: fx.roots.appData.appendingPathComponent("settings.json"), options: .atomic)
    #expect(!guardrail.allows(file, within: file.deletingLastPathComponent()))
  }

  @Test func fileExplorerShowsProjectContextAndProtection() async throws {
    let fx = try Fixture(); defer { fx.remove() }
    try ProjectProtectionFixture.plant(fx)
    let data = ClutterTest.random(8_000)
    let marked = ClutterTest.random(8_000)
    let source = ClutterTest.random(8_000)
    try fx.file("~/Projects/SampleApp/Cargo.toml")
    try fx.file("~/Projects/SampleApp/target/a.bin", contents: data)
    try fx.file("~/Projects/SampleApp/target/b.bin", contents: data)
    try fx.file("~/Projects/MarkedApp/a.bin", contents: marked)
    try fx.file("~/Projects/MarkedApp/b.bin", contents: marked)
    try fx.file("~/Projects/SampleApp/src/a.bin", contents: source)
    try fx.file("~/Projects/SampleApp/src/b.bin", contents: source)

    var scanner = ClutterTest.scanner(fx, target: fx.resolve("~/Projects"))
    scanner.work = WorkSignals(workplaces: [
      .init(path: fx.resolve("~/Projects/SampleApp").path, reason: "Open in Xcode"),
    ])
    let report = await scanner.scan(progress: ScanProgress())
    let dependency = try #require(report.result.allItems.first {
      $0.url.path == fx.resolve("~/Projects/SampleApp/target/a.bin").path
    })
    #expect(dependency.project == fx.resolve("~/Projects/SampleApp").path)
    #expect(dependency.rebuildHint?.contains("cargo build") == true)
    #expect(dependency.activityReason == "Open in Xcode" && !dependency.selected)
    let kept = try #require(report.result.allItems.first {
      $0.url.path == fx.resolve("~/Projects/MarkedApp/a.bin").path
    })
    #expect(!kept.canTrash && !kept.selected)
    let own = try #require(report.result.allItems.first {
      $0.url.path == fx.resolve("~/Projects/SampleApp/src/a.bin").path
    })
    #expect(own.project == fx.resolve("~/Projects/SampleApp").path && own.rebuildHint == nil)
  }
}
