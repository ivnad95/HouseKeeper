import Darwin
import Foundation
import os
import Testing
@testable import HousekeepingCore

/// Phase 6: repeatable, read-only measurements on fixture trees.
/// `HK_PHASE6_BENCH=1 swift test -c release -Xswiftc -DHOUSEKEEPER_DEV --filter FilesystemPerformanceBenchTests`
@Suite("Filesystem performance benchmarks", .serialized,
       .enabled(if: ProcessInfo.processInfo.environment["HK_PHASE6_BENCH"] == "1"))
struct FilesystemPerformanceBenchTests {
    private static func cpu() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        func seconds(_ t: timeval) -> Double { Double(t.tv_sec) + Double(t.tv_usec) / 1_000_000 }
        return seconds(usage.ru_utime) + seconds(usage.ru_stime)
    }

    private static func ms(_ duration: Duration) -> Double {
        Double(duration.components.seconds) * 1_000 + Double(duration.components.attoseconds) / 1e15
    }

    private func measure(_ name: String, runs: Int = 5, isolation: isolated (any Actor)? = #isolation,
                         _ body: () async throws -> Void) async rethrows {
        var wall: [Double] = []
        var cpu: [Double] = []
        for run in 0...runs {
            let before = Self.cpu()
            let start = ContinuousClock.now
            try await body()
            let elapsed = Self.ms(start.duration(to: .now))
            let used = (Self.cpu() - before) * 1_000
            if run > 0 {
                wall.append(elapsed)
                cpu.append(used)
            }
        }
        wall.sort()
        cpu.sort()
        print(String(format: "P6BENCH | %@ | %.2f | %.2f | %.2f", name, wall[wall.count / 2], wall.last ?? 0,
                     cpu[cpu.count / 2]))
    }

    private func touch(_ path: String) throws {
        let fd = open(path, O_CREAT | O_WRONLY, 0o644)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        var byte: UInt8 = 97
        _ = write(fd, &byte, 1)
        close(fd)
    }

    private func tree(_ fx: Fixture, _ base: String, folders: Int, files: Int) throws -> [URL] {
        let root = try fx.dir(base)
        var roots: [URL] = []
        for folder in 0..<folders {
            let dir = root.appendingPathComponent("com.example.cache\(folder)", isDirectory: true)
            let nested = dir.appendingPathComponent("nested", isDirectory: true)
            try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
            for file in 0..<files {
                try touch((file.isMultiple(of: 2) ? dir : nested).appendingPathComponent("f\(file).dat").path)
            }
            roots.append(dir)
        }
        return roots
    }

    @Test(arguments: [20, 1_000])
    func scanning(folders: Int) async throws {
        let fx = try Fixture(); defer { fx.remove() }
        let files = 10
        let roots = try tree(fx, "~/Library/Caches", folders: folders, files: files)
        let logs = try tree(fx, "~/Library/Logs", folders: folders / 2, files: files)
        let system = try tree(fx, "/Library/Caches", folders: folders / 2, files: files)
        let count = (roots.count + logs.count + system.count) * files
        let all = roots + logs + system
        var walker = FileWalker()
        walker.measuresSharing = true
        let measured = walker
        try await measure("FileWalker many roots (\(count) files)") {
            let totals = measured.measure(all)
            #expect(totals.reduce(0) { $0 + $1.files } == count)
        }
        try await measure("FileWalker single root (\(roots.count * files) files)") {
            #expect(measured.measure(fx.resolve("~/Library/Caches")).files == roots.count * files)
        }
        let scanner = CleanupScanner(roots: fx.roots, commands: RecordingCommandRunner())
        try await measure("Cleanup scan (\(count) files)") {
            let result = await scanner.scan()
            #expect(!result.wasCancelled)
            #expect(result.allItems.count >= roots.count)
        }
        let cancelled = ScanProgress()
        cancelled.cancel()
        try await measure("FileWalker cancelled before start (\(count) files)") {
            #expect(FileWalker(progress: cancelled).measure(all).allSatisfy { $0.files == 0 })
        }
    }

    @Test func cancellationInsideLargeDirectory() async throws {
        let fx = try Fixture(); defer { fx.remove() }
        let root = try fx.dir("~/Desktop/flat")
        // Several folders spread through the listing; the first one seen cancels the walk.
        for index in 0..<20 { try fx.dir("~/Desktop/flat/dir\(index)") }
        for index in 0..<40_000 { try touch(root.appendingPathComponent("file-\(index).dat").path) }

        var clutterSeen = 0
        try await measure("ClutterWalker cancel in 40,000-file directory") {
            let progress = ScanProgress()
            var walker = ClutterWalker(minimumRecordSize: 1, progress: progress)
            walker.threadCount = 1
            walker.excludeDirectory = { _ in progress.cancel(); return false }
            let result = walker.walk(root.path)
            clutterSeen = result.filesSeen
        }
        print("P6COUNT | ClutterWalker files read before cancelled walk returned | \(clutterSeen)")

        var spaceSeen = 0
        try await measure("SpaceScanner cancel in 40,000-file directory") {
            let progress = ScanProgress()
            var scanner = SpaceScanner()
            scanner.threadCount = 1
            scanner.willReadFolder = { _ in progress.cancel() }
            spaceSeen = scanner.scan(root, name: "flat", progress: progress).stats.files
        }
        print("P6COUNT | SpaceScanner files read when cancelled on entering directory | \(spaceSeen)")
    }

    @Test func duplicates() async throws {
        let fx = try Fixture(); defer { fx.remove() }
        let root = try fx.dir("~/Desktop/duplicates")
        for index in 0..<60 {
            var data = Data(repeating: UInt8(index), count: 160_000 + index)
            data[0] = UInt8(index & 0xff)
            try fx.file("~/Desktop/duplicates/a\(index).bin", contents: data)
            let original = root.appendingPathComponent("a\(index).bin")
            try #require(clonefile(original.path, root.appendingPathComponent("b\(index).bin").path, 0) == 0)
        }
        var clutter = ClutterWalker(minimumRecordSize: 1)
        clutter.collectEmpties = false
        let files = clutter.walk(root.path).files
        try await measure("DuplicateFinder 60 APFS clone pairs") {
            let result = DuplicateFinder(minimumSize: 1).find(in: files)
            #expect(result.groups.count == 60)
        }
    }

    @Test @MainActor func largeResultPreparation() async throws {
        let fx = try Fixture(); defer { fx.remove() }
        let root = try fx.dir("~/Library/Caches")
        let count = 5_000
        let items = (0..<count).map { index in
            ScanItem(url: root.appendingPathComponent("com.example.item\(index)"), allowedRoot: root,
                     allocatedSize: Int64(index + 1), logicalSize: Int64(index + 1), category: "userCaches",
                     risk: .safe, isDirectory: false, canTrash: true)
        }
        let work = WorkSignals()
        try await measure("Main-thread classification (\(count) items, no active work)") {
            var recommended = 0
            for item in items {
                let activity = work.activity(for: item.url.path)
                if CleaningTierClassifier.tier(for: item, activity: activity) == .recommended { recommended += 1 }
            }
            #expect(recommended == count)
        }
        let active = WorkSignals(workplaces: [
            .init(path: "/tmp/hk-active-project-a", reason: "Open"),
            .init(path: "/tmp/hk-active-project-b", reason: "Open"),
            .init(path: "/tmp/hk-active-project-c", reason: "Open"),
        ])
        try await measure("Main-thread classification (\(count) items, active work)") {
            var recommended = 0
            for item in items where active.activity(for: item.url.path) == nil { recommended += 1 }
            #expect(recommended == count)
        }
        try await measure("Fold selected items (\(count) items)") {
            #expect(ScanItemFolding.outermost(items).count == count)
        }
        let result = ModuleResult(module: .cleanup,
                                  categories: [CategoryResult(info: CleanupCatalog.userCaches, items: items)],
                                  startedAt: Date(), finishedAt: Date())
        try await measure("Build result index (\(count) items)") {
            #expect(ResultIndex(result).allItems.count == count)
        }
    }
}
