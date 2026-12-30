import Foundation
import Testing
@testable import HousekeepingCore

@Suite("Cleaning tier classification")
struct ClassificationTierTests {
  private func item(
    category: String = "userCaches",
    risk: Risk = .safe,
    canTrash: Bool = true,
    path: String = "/Users/me/Library/Caches/x"
  ) -> ScanItem {
    let url = URL(fileURLWithPath: path)
    return ScanItem(
      url: url,
      allowedRoot: url.deletingLastPathComponent(),
      allocatedSize: 1_000,
      logicalSize: 1_000,
      category: category,
      risk: risk,
      isDirectory: true,
      canTrash: canTrash
    )
  }

  @Test func recommendedForSafeActionableCaches() {
    #expect(CleaningTierClassifier.tier(for: item()) == .recommended)
  }

  @Test func reviewWhenMarkedReview() {
    #expect(CleaningTierClassifier.tier(for: item(risk: .review)) == .reviewRequired)
  }

  @Test func protectedWhenNotTrashable() {
    #expect(CleaningTierClassifier.tier(for: item(canTrash: false)) == .protected)
  }

  @Test func advancedForSensitiveCategories() {
    #expect(CleaningTierClassifier.tier(for: item(category: CleanupCatalog.iosBackups.id)) == .advanced)
    #expect(CleaningTierClassifier.tier(for: item(category: CleanupCatalog.aiModels.id)) == .advanced)
  }

  @Test func reviewWhenWorkInProgress() {
    let work = WorkSignals(workplaces: [.init(path: "/Users/me/Dev/App", reason: "Open in Cursor")])
    let subject = item(path: "/Users/me/Dev/App/.next/cache")
    #expect(CleaningTierClassifier.tier(for: subject, work: work) == .reviewRequired)
  }

  @Test func measuredCategoryFractionTracksPartialResults() {
    var measuring = CategoryResult(info: CleanupCatalog.userCaches)
    measuring.isMeasuring = true
    let done = CategoryResult(info: CleanupCatalog.userLogs)
    let result = ModuleResult(module: .cleanup, categories: [measuring, done], startedAt: Date(), finishedAt: Date())
    #expect(result.measuredCategoryFraction == 0.5)
    #expect(result.isPartial == true)
  }
}
extension ClassificationTierTests {
    @Test func systemOverviewKeepsAdvancedClassification() {
        let subject = item(category: "cleanup.packageCaches")
        #expect(CleaningTierClassifier.tier(for: subject) == .advanced)
        #expect(CleaningTierClassifier.tier(for: item(category: CleanupCatalog.systemLogs.id)) == .advanced)
    }

    @Test func permissionsLowerTheRecommendation() {
        #expect(CleaningTierClassifier.tier(for: item(), permission: .fullDiskAccess) == .reviewRequired)
        #expect(CleaningTierClassifier.tier(for: item(), permission: .administrator) == .advanced)
        #expect(CleaningTierClassifier.tier(for: item(canTrash: false), permission: .administrator) == .protected)
        #expect(CleaningTierClassifier.tier(for: item(), ambiguous: true) == .reviewRequired)
    }

    @Test func categoryAndOpenOwnerAreRespected() {
        let listed = CategoryResult(info: CleanupCatalog.mailAttachments)
        #expect(CleaningTierClassifier.tier(for: item(), category: listed, work: WorkSignals()) == .protected)
        var open = item()
        open.quitOwnerFirst = true
        #expect(CleaningTierClassifier.tier(for: open) == .reviewRequired)
        let advanced = CategoryResult(info: CleanupCatalog.packageCaches)
        #expect(CleaningTierClassifier.tier(for: item(), category: advanced, work: WorkSignals()) == .advanced)
    }

    @Test func activeProjectRequiresReview() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let cache = try fixture.file("~/Library/Caches/build/data")
        let project = try fixture.dir("~/Developer/Example")
        var subject = ScanItem(url: cache, allowedRoot: cache.deletingLastPathComponent(), allocatedSize: 100,
                               logicalSize: 100, category: "userCaches", risk: .safe, isDirectory: false, canTrash: true)
        subject.project = project.path
        let work = WorkSignals(workplaces: [.init(path: project.path, reason: "Open in Xcode")])
        #expect(CleaningTierClassifier.tier(for: subject, work: work) == .reviewRequired)
    }

    @Test func pathGuardRefusalsAreProtected() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let cache = try fixture.file("~/Library/Caches/example/data")
        let key = try fixture.file("~/Library/Keychains/login")
        let link = try fixture.symlink("~/Library/Caches/example/link", to: key.path)
        let root = fixture.home.appendingPathComponent("Library/Caches")
        let guardrail = PathGuard(roots: fixture.roots)

        func subject(_ url: URL, root: URL) -> ScanItem {
            ScanItem(url: url, allowedRoot: root, allocatedSize: 100, logicalSize: 100,
                     category: "userCaches", risk: .safe, isDirectory: false, canTrash: true)
        }
        #expect(CleaningTierClassifier.validatedTier(for: subject(cache, root: root), pathGuard: guardrail) == .recommended)
        #expect(CleaningTierClassifier.validatedTier(for: subject(link, root: root), pathGuard: guardrail) == .protected)
        #expect(CleaningTierClassifier.validatedTier(
            for: subject(key, root: key.deletingLastPathComponent()), pathGuard: guardrail) == .protected)
        let missing = root.appendingPathComponent("missing")
        #expect(CleaningTierClassifier.validatedTier(for: subject(missing, root: root), pathGuard: guardrail) == .protected)
        #expect(FileManager.default.fileExists(atPath: cache.path))
        #expect(FileManager.default.fileExists(atPath: key.path))
    }
  private func scan(_ fx: Fixture, _ options: CleanupOptions = CleanupOptions()) async -> ModuleResult {
    await CleanupScanner(roots: fx.roots, pathGuard: PathGuardTests.makeGuard(fx), options: options).scan()
  }

  private func combine(_ parts: [SmartCarePart: SmartCarePartResult]) -> ModuleResult {
    SmartCareCombiner.combine(parts, startedAt: Date(), finishedAt: Date()).result
  }

  private func entry(_ path: String, bytes: Int64, batch: UUID) -> LedgerEntry {
    LedgerEntry(id: UUID(), batch: batch, date: Date(), module: .cleanup,
                original: path, trashed: "/fixture/.Trash/" + (path as NSString).lastPathComponent,
                allowedRoot: (path as NSString).deletingLastPathComponent, bytes: bytes,
                device: nil, inode: nil, volumeUUID: nil)
  }

  @Test func advancedCategoriesAreNeverPreselectedAcrossModules() {
    for category in CleaningTierCatalog.advancedCategories {
      for risk in [Risk.safe, .review] {
        var subject = item(category: category, risk: risk)
        #expect(subject.cleaningTier == .advanced, "\(category)")
        #expect(!subject.selected, "\(category)")

        // Even a caller that marks the item selected can't make it an automatic choice.
        subject.selected = true
        let info = CategoryInfo(id: category, group: CleanupCatalog.developer, title: category,
                                symbol: "folder", explanation: "", actionable: true)
        let result = ModuleResult(module: .cleanup, categories: [CategoryResult(info: info, items: [subject])],
                                  startedAt: Date(), finishedAt: Date())
        #expect(result.preselectedIDs.isEmpty)
        #expect(QuickCleanPlan(result: result).isEmpty)

        let combined = combine([.cleanup: SmartCarePartResult(categories: result.categories)])
        #expect(combined.allItems.count == 1)
        #expect(combined.allItems.first?.category == "cleanup.\(category)")
        #expect(combined.allItems.first?.cleaningTier == .advanced)
        #expect(combined.preselectedIDs.isEmpty)
      }
    }
  }

  @Test func scannedOwnerStateDeterminesRecommendation() async throws {
    let fx = try Fixture(); defer { fx.remove() }
    _ = try fx.plist("/Applications/Example.app/Contents/Info.plist",
                     ["CFBundleIdentifier": "com.example.app", "CFBundleName": "Example"])
    let cache = try fx.file("~/Library/Caches/com.example.app/data.bin", bytes: 8_000).deletingLastPathComponent()

    let closed = try #require(await scan(fx).allItems.first { $0.url.lastPathComponent == cache.lastPathComponent })
    #expect(closed.quitOwnerFirst)
    #expect(closed.scanActivity == nil)
    #expect(closed.cleaningTier == .recommended)
    #expect(closed.isPreselected)
    #expect(CleaningTierClassifier.tier(for: closed, openApps: ["COM.EXAMPLE.APP"]) == .reviewRequired)
    #expect(CleaningTierClassifier.tier(for: closed, openApps: ["com.other.app"]) == .recommended)

    let opened = await scan(fx, CleanupOptions(openApps: ["com.example.app"]))
    let held = try #require(opened.allItems.first { $0.id == closed.id })
    #expect(held.scanActivity != nil)
    #expect(held.cleaningTier == .reviewRequired)
    #expect(!opened.preselectedIDs.contains(held.id))

    let combined = combine([.cleanup: SmartCarePartResult(categories: opened.categories)])
    #expect(combined.allItems.first { $0.id == held.id }?.scanActivity == held.scanActivity)
    #expect(combined.allItems.first { $0.id == held.id }?.cleaningTier == .reviewRequired)
  }

  @Test func scannedSystemCategoriesDependOnHelperAndProtection() async throws {
    let fx = try Fixture(); defer { fx.remove() }
    try fx.file("/Library/Caches/example-system/data", bytes: 8_000)
    try fx.file("/Library/Logs/example-system/log.txt", bytes: 8_000)
    try fx.file("~/.Trash/old.bin", bytes: 8_000)
    try fx.file("~/Library/Developer/CoreSimulator/Caches/example/data", bytes: 8_000)

    let ordinary = await scan(fx)
    for id in ["systemCaches", "systemLogs", "trashBins"] {
      let items = try #require(ordinary.categories.first { $0.id == id }).items
      #expect(!items.isEmpty, "\(id)")
      #expect(items.allSatisfy { $0.cleaningTier == .protected && !$0.selected }, "\(id)")
    }

    let privileged = await scan(fx, CleanupOptions(privileged: true))
    for id in ["systemCaches", "systemLogs", "simulatorCaches"] {
      let items = try #require(privileged.categories.first { $0.id == id }).items
      #expect(!items.isEmpty, "\(id)")
      #expect(items.allSatisfy { $0.cleaningTier == .advanced && !$0.selected }, "\(id)")
    }

    let listOnly = CategoryInfo(id: "userCaches", group: CleanupCatalog.systemJunk, title: "List only",
                                symbol: "eye", explanation: "", actionable: false)
    let safe = item()
    let result = ModuleResult(module: .cleanup, categories: [CategoryResult(info: listOnly, items: [safe])],
                              startedAt: Date(), finishedAt: Date())
    #expect(result.categories[0].cleaningTier(of: safe) == .protected)
    #expect(result.preselectedIDs.isEmpty)
    #expect(QuickCleanPlan(result: result).isEmpty)
  }

  @Test func activeProjectIsPreservedInSystemOverview() async throws {
    let fx = try Fixture(); defer { fx.remove() }
    let project = try fx.dir("~/Developer/App")
    let workspace = try fx.dir("~/Developer/App/App.xcodeproj")
    _ = try fx.plist("~/Library/Developer/Xcode/DerivedData/App-abc/info.plist", ["WorkspacePath": workspace.path])
    let build = try fx.file("~/Library/Developer/Xcode/DerivedData/App-abc/Build/x.o", bytes: 8_000)
    for url in [build, fx.resolve("~/Library/Developer/Xcode/DerivedData/App-abc/info.plist")] {
      try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-90 * 86_400)],
                                            ofItemAtPath: url.path)
    }

    let idle = await scan(fx)
    let idleItem = try #require(idle.categories.first { $0.id == "xcodeBuildData" }?.items.first)
    #expect(idleItem.cleaningTier == .recommended)

    let work = WorkSignals(workplaces: [.init(path: project.path, reason: "Open in Xcode")])
    #expect(CleaningTierClassifier.tier(for: idleItem, work: work) == .reviewRequired)

    let active = await scan(fx, CleanupOptions(work: work))
    let combined = combine([.cleanup: SmartCarePartResult(categories: active.categories)])
    let merged = try #require(combined.allItems.first { $0.id == idleItem.id })
    #expect(merged.project == workspace.path)
    #expect(merged.rebuildHint == idleItem.rebuildHint)
    #expect(merged.scanActivity == "Open in Xcode")
    #expect(merged.cleaningTier == .reviewRequired)
    #expect(!merged.selected)
  }

  @Test func systemOverviewKeepsTheMostCautiousTier() {
    let advanced = item(category: "packageCaches")
    var duplicate = item(category: "dupes.other")
    duplicate.sharedSize = 200
    let duplicates = CategoryInfo(id: "dupes.other", group: ClutterCatalog.duplicates, title: "Duplicates",
                                  symbol: "doc", explanation: "", actionable: true)
    let combined = combine([
      .cleanup: SmartCarePartResult(categories: [CategoryResult(info: CleanupCatalog.packageCaches, items: [advanced])]),
      .duplicates: SmartCarePartResult(categories: [CategoryResult(info: duplicates, items: [duplicate])]),
    ])
    #expect(combined.allItems.count == 1)
    #expect(combined.allItems.first?.cleaningTier == .advanced)

    let reverse = combine([
      .cleanup: SmartCarePartResult(categories: [CategoryResult(info: CleanupCatalog.userCaches, items: [item()])]),
      .duplicates: SmartCarePartResult(categories: [CategoryResult(info: duplicates, items: [advanced])]),
    ])
    #expect(reverse.allItems.first?.cleaningTier == .advanced)
    #expect(reverse.preselectedIDs.isEmpty)

    let protected = item(category: "dupes.other", canTrash: false)
    let locked = combine([
      .cleanup: SmartCarePartResult(categories: [CategoryResult(info: CleanupCatalog.userCaches, items: [item()])]),
      .duplicates: SmartCarePartResult(categories: [CategoryResult(info: duplicates, items: [protected])]),
    ])
    #expect(locked.allItems.first?.cleaningTier == .protected)
    #expect(locked.preselectedIDs.isEmpty)
  }

  @Test func pathGuardAndPreflightOverrideRecommendations() throws {
    let fx = try Fixture(); defer { fx.remove() }
    let guarder = PathGuardTests.makeGuard(fx)
    let safeURL = try fx.file("~/Library/Caches/safe/data", bytes: 4_000)
    let keyURL = try fx.file("~/Library/Keychains/login.keychain", bytes: 4_000)
    let outside = try fx.file("~/Elsewhere/data", bytes: 4_000)
    let link = try fx.symlink("~/Library/Caches/link", to: outside.path)

    func make(_ url: URL) -> ScanItem {
      ScanItem(url: url, allowedRoot: fx.roots.home("Library"), allocatedSize: 4_000, logicalSize: 4_000,
               category: "userCaches", risk: .safe, isDirectory: false, canTrash: true)
    }
    #expect(CleaningTierClassifier.tier(for: make(safeURL), pathGuard: guarder) == .recommended)
    #expect(CleaningTierClassifier.tier(for: make(keyURL), pathGuard: guarder) == .protected)
    #expect(CleaningTierClassifier.tier(for: make(link), pathGuard: guarder) == .protected)
    #expect(CleaningTierClassifier.tier(for: make(fx.resolve("~/Library/Caches/missing")), pathGuard: guarder) == .reviewRequired)

    let subject = make(safeURL)
    #expect(CleaningTierClassifier.tier(for: subject, block: .guarded("Protected")) == .protected)
    #expect(CleaningTierClassifier.tier(for: subject, block: .protectedByMacOS) == .protected)
    #expect(CleaningTierClassifier.tier(for: subject, block: .needsAdministrator(helperCanHelp: true)) == .advanced)
    #expect(CleaningTierClassifier.tier(for: subject, block: .inUse) == .reviewRequired)
    #expect(CleaningTierClassifier.tier(for: item(canTrash: false), block: .needsAdministrator(helperCanHelp: true)) == .protected)
  }

  @Test func fileExplorerClassifiesDuplicatesAndPersonalFiles() async throws {
    let fx = try Fixture(); defer { fx.remove() }
    let folder = try fx.dir("~/Files")
    try fx.file("~/Files/a.bin", bytes: 80_000)
    try fx.file("~/Files/b.bin", bytes: 80_000)
    try fx.file("~/Files/personal.bin", contents: Data(repeating: 0x62, count: 120_000))
    var options = ClutterOptions()
    options.useSpotlight = false
    options.largeMinimum = 100_000
    options.includeDownloads = false
    let report = await ClutterScanner(roots: fx.roots, target: folder, options: options,
                                      pathGuard: PathGuardTests.makeGuard(fx)).scan()
    let duplicates = report.result.allItems.filter { $0.category.hasPrefix("dupes.") }
    #expect(duplicates.count == 2)
    #expect(duplicates.filter { $0.cleaningTier == .recommended }.count == 1)
    #expect(duplicates.filter { $0.cleaningTier == .reviewRequired }.count == 1)
    let personal = try #require(report.result.allItems.first { $0.url.lastPathComponent == "personal.bin" })
    #expect(personal.cleaningTier == .reviewRequired)

    let combined = combine([.duplicates: SmartCarePartResult(categories: report.result.categories)])
    for original in report.result.allItems {
      #expect(combined.allItems.first { $0.id == original.id }?.cleaningTier == original.cleaningTier)
    }
  }

  @Test func storageAtlasUsesItsProtectionPolicy() async throws {
    let fx = try Fixture(); defer { fx.remove() }
    let personal = try fx.file("~/Files/personal.bin", bytes: 80_000)
    try fx.file("~/Library/Keychains/login.keychain", bytes: 80_000)
    try fx.dir("~/Files/Pictures.photoslibrary")
    let tree = SpaceScanner().scan(fx.home)
    let policy = SpaceLensPolicy(roots: fx.roots, pathGuard: PathGuardTests.makeGuard(fx))
    func tier(_ path: String) throws -> CleaningTier {
      let id = try #require(tree.ids.first { tree.url(of: $0).path == path })
      return CleaningTierClassifier.tier(spaceProtection: policy.protection(of: id, in: tree))
    }
    #expect(try tier(personal.path) == .reviewRequired)
    #expect(try tier(fx.resolve("~/Library/Keychains").path) == .protected)
    #expect(try tier(fx.resolve("~/Files/Pictures.photoslibrary").path) == .protected)
    #expect(CleaningTierClassifier.tier(spaceProtection: policy.protection(of: SpaceTree.rootID, in: tree)) == .protected)

    // A stale selection whose file became protected is refused before anything moves.
    let id = try #require(tree.ids.first { tree.url(of: $0).path == personal.path })
    var selection = SpaceSelection()
    let selected = selection.toggle(id, in: tree, policy: policy)
    #expect(selected)
    try FileManager.default.removeItem(at: personal)
    try FileManager.default.createSymbolicLink(at: personal, withDestinationURL: fx.resolve("~/Library/Keychains/login.keychain"))
    let result = SpaceLensActions.trash(selection, in: tree, policy: policy, service: TrashService(roots: fx.roots))
    #expect(result.refused == [id])
    #expect(result.outcome.moved.isEmpty)
    #expect(result.receipt.movedBytes == 0)
    #expect(result.receipt.notMovedCount == 1)
    #expect(result.receipt.notMovedBytes == tree.size(of: id))
    #expect(FileManager.default.fileExists(atPath: fx.resolve("~/Library/Keychains/login.keychain").path))
  }

  @Test func receiptCountsDuplicateSelectionsOnceAndMatchesLinkedParents() throws {
    let fx = try Fixture(); defer { fx.remove() }
    let real = try fx.file("~/Library/Caches/app/data", bytes: 8_000)
    let alias = try fx.symlink("~/CacheAlias", to: real.deletingLastPathComponent().path)
    let aliased = alias.appendingPathComponent("data")
    let held = try fx.file("~/Library/Caches/app/held", bytes: 4_000)
    let batch = UUID()
    let line = CleanupReceipt.Line(path: aliased.path, bytes: 8_000, sharedBytes: 3_000)
    let heldLine = CleanupReceipt.Line(path: held.path, bytes: 4_000, sharedBytes: 4_000)
    let outcome = TrashOutcome(batch: batch, moved: [entry(real.path, bytes: 8_000, batch: batch)],
                               failures: [TrashFailure(path: held.path, reason: "in use")])
    let receipt = CleanupReceipt(selected: [line, line, heldLine], outcome: outcome)
    #expect(receipt.selectedCount == 2)
    #expect(receipt.selectedBytes == 12_000)
    #expect(receipt.movedCount == 1)
    #expect(receipt.movedBytes == 8_000)
    #expect(receipt.sharedBytes == 3_000)
    #expect(receipt.estimatedReclaimBytes == 5_000)
    #expect(receipt.reclaimedBytes == 0)
    #expect(receipt.notMovedCount == 1)
    #expect(receipt.notMovedBytes == 4_000)
  }

  @Test func receiptAndEstimateExcludeUnmovedSharedData() {
    var first = item(path: "/fixture/Caches/a")
    first.sharedSize = 400
    var second = item(path: "/fixture/Caches/b")
    second.sharedSize = 700
    let estimate = CleanupEstimate(items: [first, first, second])
    #expect(estimate.movableBytes == 2_000)
    #expect(estimate.sharedBytes == 1_100)
    #expect(estimate.estimatedReclaimBytes == 900)

    let batch = UUID()
    let failed = TrashOutcome(batch: batch, moved: [], failures: [])
    let nothing = CleanupReceipt(selected: [first, second].map(CleanupReceipt.Line.init), outcome: failed)
    #expect(nothing.movedBytes == 0 && nothing.sharedBytes == 0 && nothing.estimatedReclaimBytes == 0)
    #expect(nothing.notMovedCount == 2)

    // The item shrank after scanning: shared bytes are bounded by what actually moved.
    let shrunk = TrashOutcome(batch: batch, moved: [entry(first.url.path, bytes: 300, batch: batch)], failures: [])
    let receipt = CleanupReceipt(selected: [first, second].map(CleanupReceipt.Line.init), outcome: shrunk)
    #expect(receipt.sharedBytes == 300)
    #expect(receipt.estimatedReclaimBytes == 0)
    #expect(receipt.reclaimedBytes == 0)
  }

  @Test func menuBarResultKeepsSharedAndUnmovedBytes() throws {
    var first = item(path: "/fixture/Caches/a")
    first.sharedSize = 400
    let second = item(path: "/fixture/Caches/b")
    let result = ModuleResult(module: .cleanup,
                              categories: [CategoryResult(info: CleanupCatalog.userCaches, items: [first, second])],
                              startedAt: Date(), finishedAt: Date())
    var clean = QuickClean()
    clean.startScan()
    clean.finishScan(result)
    let requested = clean.requestConfirmation()
    #expect(requested)
    let confirmed = clean.confirm()
    _ = try #require(confirmed)
    let batch = UUID()
    clean.finishCleaning(TrashOutcome(batch: batch, moved: [entry(first.url.path, bytes: 1_000, batch: batch)],
                                      failures: [TrashFailure(path: second.url.path, reason: "in use")]))
    guard case .cleaned(let receipt) = clean.phase else {
      Issue.record("Expected a completed menu bar clean")
      return
    }
    let details = try #require(receipt.details)
    #expect(details.movedBytes == 1_000)
    #expect(details.sharedBytes == 400)
    #expect(details.estimatedReclaimBytes == 600)
    #expect(details.notMovedCount == 1)
    #expect(details.reclaimedBytes == 0)
  }

  @Test func resultWordingSeparatesMovingFromFreeingSpace() {
    let batch = UUID()
    let line = CleanupReceipt.Line(path: "/fixture/a", bytes: 1_000)
    let moved = CleanupReceipt(selected: [line],
                               outcome: TrashOutcome(batch: batch, moved: [entry(line.path, bytes: 1_000, batch: batch)],
                                                     failures: []))
    let format: (Int64) -> String = { "\($0) bytes" }
    #expect(ResultWording.movedDetail(count: 1).contains("hasn't freed any space yet"))
    #expect(ResultWording.estimateDetail(estimated: 1_000, format: format).contains("1000 bytes"))
    #expect(ResultWording.receiptDetail(moved, format: format).isEmpty)
    let failed = CleanupReceipt(selected: [line], outcome: TrashOutcome(batch: batch, moved: [], failures: []))
    #expect(ResultWording.receiptDetail(failed, format: format).contains("1 item (1000 bytes)"))
  }
}

extension ClassificationTierTests {
    @Test func recordedPathChecksKeepRootsSeparateAndRefresh() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let cache = try fixture.file("~/Library/Caches/example/data")
        let other = try fixture.dir("~/Library/Caches/other")
        let root = cache.deletingLastPathComponent()
        let guardrail = PathGuard(roots: fixture.roots)

        func subject(_ url: URL, root: URL) -> ScanItem {
            ScanItem(url: url, allowedRoot: root, allocatedSize: 100, logicalSize: 100,
                     category: "userCaches", risk: .safe, isDirectory: false, canTrash: true)
        }
        let valid = subject(cache, root: root)
        let wrongRoot = subject(cache, root: other)
        let missingRoot = subject(cache, root: other.appendingPathComponent("missing"))
        let items = [valid, wrongRoot, missingRoot, valid]
        let checked = CleaningPathValidation(items: items, pathGuard: guardrail)
        for subject in items {
            #expect(checked.tier(for: subject, category: nil, work: WorkSignals())
                    == CleaningTierClassifier.validatedTier(for: subject, pathGuard: guardrail))
        }
        #expect(checked.tier(for: valid, category: nil, work: WorkSignals()) == .recommended)
        #expect(checked.tier(for: wrongRoot, category: nil, work: WorkSignals()) == .protected)
        #expect(checked.tier(for: missingRoot, category: nil, work: WorkSignals()) == .protected)

        let moved = root.appendingPathComponent("moved")
        try FileManager.default.moveItem(at: cache, to: moved)
        let removed = CleaningPathValidation(items: [valid], pathGuard: guardrail)
        #expect(removed.tier(for: valid, category: nil, work: WorkSignals()) == .protected)

        try FileManager.default.moveItem(at: moved, to: cache)
        let restored = CleaningPathValidation(items: [valid], pathGuard: guardrail)
        #expect(restored.tier(for: valid, category: nil, work: WorkSignals()) == .recommended)

        let key = try fixture.file("~/Library/Keychains/login")
        try FileManager.default.removeItem(at: cache)
        try FileManager.default.createSymbolicLink(at: cache, withDestinationURL: key)
        let linked = CleaningPathValidation(items: [valid], pathGuard: guardrail)
        #expect(linked.tier(for: valid, category: nil, work: WorkSignals()) == .protected)
        #expect(FileManager.default.fileExists(atPath: key.path))
    }

    @Test func advancedCategoriesRemainAdvancedWithPartialPermissions() {
        for categoryInfo in [CleanupCatalog.simulatorCaches, CleanupCatalog.packageCaches] {
            let category = CategoryResult(info: categoryInfo, needsPermission: .fullDiskAccess)
            let same = item(category: categoryInfo.id)
            #expect(CleaningTierClassifier.tier(for: same, permission: .fullDiskAccess) == .advanced)
            #expect(CleaningTierClassifier.tier(for: same, category: category, work: WorkSignals()) == .advanced)
            #expect(CleaningTierClassifier.tier(for: item(), category: category, work: WorkSignals()) == .advanced)
            #expect(CleaningTierClassifier.tier(for: item(canTrash: false), category: category,
                                                work: WorkSignals()) == .protected)
        }
    }
}
