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