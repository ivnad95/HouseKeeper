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
    #expect(scan.allItems.filter { $0.url.path.hasPrefix(project + "/") }.allSatisfy { !$0.canTrash && !$0.selected })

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
