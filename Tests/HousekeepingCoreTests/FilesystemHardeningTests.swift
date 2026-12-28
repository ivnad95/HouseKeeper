import Darwin
import Foundation
import Testing
@testable import HousekeepingCore

@Suite("Filesystem hardening")
struct FilesystemHardeningTests {
    private func scanned(_ url: URL) throws -> ClutterFile {
        try #require(ClutterReportBuilder.statFile(url.path))
    }

    @Test(arguments: [1, 4]) func manyRootsKeepSeparateTotals(threads: Int) throws {
        let fx = try Fixture(); defer { fx.remove() }
        var roots: [URL] = []
        for index in 0..<40 {
            let file = try fx.file("/many/\(index)/nested/data.bin", bytes: 4_096 * (index % 3 + 1))
            roots.append(file.deletingLastPathComponent().deletingLastPathComponent())
        }
        let missing = fx.resolve("/many/missing")
        roots.append(missing)
        var walker = FileWalker()
        walker.threadCount = threads
        let totals = walker.measure(roots)
        #expect(totals.count == roots.count)
        for index in 0..<40 {
            #expect(totals[index].files == 1)
            #expect(totals[index].directories == 2)
            #expect(totals[index].logical == Int64(4_096 * (index % 3 + 1)))
            #expect(totals[index].rootError == 0)
        }
        #expect(totals[40].rootError == ENOENT)
    }

    @Test func cancelledScansLeaveLargeDirectoryUnread() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let folder = try fx.dir("~/Desktop/large")
        for index in 0..<1_000 {
            let fd = open(folder.appendingPathComponent("file-\(index)").path, O_CREAT | O_WRONLY, 0o644)
            if fd >= 0 {
                var byte: UInt8 = 1
                _ = write(fd, &byte, 1)
                close(fd)
            }
        }
        let progress = ScanProgress()
        progress.cancel()
        var walker = FileWalker(progress: progress)
        walker.threadCount = 0
        #expect(walker.measure(folder).files == 0)

        var clutter = ClutterWalker(progress: progress)
        clutter.threadCount = 0
        #expect(clutter.walk(folder.path).files.isEmpty)
        #expect(ClutterWalker().walk(folder.path).files.count == 1_000)

        let fd = openDirectoryNoFollow(folder.path)
        try #require(fd >= 0)
        defer { close(fd) }
        var seen = 0
        let status = BulkReader().forEachEntry(directoryFD: fd, shouldStop: { seen >= 10 }) { _ in seen += 1 }
        #expect(status == ECANCELED)
        #expect(seen >= 10 && seen <= 128)
    }

    @Test func clonesAreListedButDoNotPromiseSharedSpace() async throws {
        let fx = try Fixture(); defer { fx.remove() }
        let data = ClutterTest.random(262_144)
        let original = try fx.file("~/Desktop/a.bin", contents: data)
        let clone = fx.resolve("~/Desktop/b.bin")
        try #require(clonefile(original.path, clone.path, 0) == 0)
        try ClutterTest.setDates(original, created: ClutterTest.daysAgo(30))
        try ClutterTest.setDates(clone, created: ClutterTest.daysAgo(2))

        var report = await ClutterTest.scanner(fx).scan()
        var set = try #require(report.duplicateSets.first)
        #expect(Set(set.members) == Set([original.path, clone.path]))
        #expect(set.reclaimable == 0)

        let independent = try fx.file("~/Desktop/c.bin", contents: data)
        try ClutterTest.setDates(independent, created: ClutterTest.daysAgo(1))
        report = await ClutterTest.scanner(fx).scan()
        set = try #require(report.duplicateSets.first)
        #expect(set.members.count == 3)
        #expect(set.keeper == original.path)
        #expect(set.reclaimable == (try scanned(independent)).allocatedSize)
    }

    @Test func separateCloneFamilyIsCountedOnce() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let data = ClutterTest.random(262_144)
        let keeper = try fx.file("~/Desktop/keeper.bin", contents: data)
        let first = try fx.file("~/Desktop/first.bin", contents: data)
        let second = fx.resolve("~/Desktop/second.bin")
        try #require(clonefile(first.path, second.path, 0) == 0)
        let files = try [keeper, first, second].map(scanned)
        #expect(DuplicateSpace.reclaimable(files) == files[1].allocatedSize)

        // A clone outside the scanned set keeps the shared blocks on disk.
        let outside = fx.resolve("~/outside.bin")
        try #require(clonefile(first.path, outside.path, 0) == 0)
        #expect(DuplicateSpace.reclaimable(files) == 0)
    }

    @Test func partiallyRewrittenCloneCountsOnlyPrivateBytes() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let data = ClutterTest.random(262_144)
        let keeper = try fx.file("~/Desktop/keeper.bin", contents: data)
        let clone = fx.resolve("~/Desktop/clone.bin")
        try #require(clonefile(keeper.path, clone.path, 0) == 0)
        let handle = try FileHandle(forWritingTo: clone)
        var changed = data[0]
        changed ^= 0xFF
        try handle.write(contentsOf: Data([changed]))
        try handle.synchronize()
        try handle.close()
        let files = try [keeper, clone].map(scanned)
        let bytes = DuplicateSpace.reclaimable(files)
        #expect(bytes > 0 && bytes < files[1].allocatedSize)
    }

    @Test func hardLinkedDuplicateFreesNothingUntilLastNameGoes() async throws {
        let fx = try Fixture(); defer { fx.remove() }
        let data = ClutterTest.random(262_144)
        let keeper = try fx.file("~/Desktop/keeper.bin", contents: data)
        let copy = try fx.file("~/Desktop/copy.bin", contents: data)
        let outside = fx.resolve("/outside-link.bin")
        try #require(link(copy.path, outside.path) == 0)
        try ClutterTest.setDates(keeper, created: ClutterTest.daysAgo(30))
        try ClutterTest.setDates(copy, created: ClutterTest.daysAgo(2))

        let report = await ClutterTest.scanner(fx).scan()
        let set = try #require(report.duplicateSets.first)
        #expect(set.members.count == 2)
        #expect(set.reclaimable == 0)

        let files = try [keeper, copy].map(scanned)
        try FileManager.default.removeItem(at: outside)
        #expect(DuplicateSpace.reclaimable(files) == files[1].allocatedSize)

        // A different file at the same path isn't counted as the scanned one.
        try FileManager.default.moveItem(at: copy, to: fx.resolve("/moved.bin"))
        try fx.file("~/Desktop/copy.bin", contents: data)
        #expect(DuplicateSpace.reclaimable(files) == 0)

        let progress = ScanProgress()
        progress.cancel()
        let recorder = PathRecorder()
        let outcome = DuplicateFinder(progress: progress, onRead: { recorder.add($0) }).find(in: files)
        #expect(outcome.groups.isEmpty && recorder.paths.isEmpty)
    }

    @Test func foldingMatchesAncestorChecksForUnusualSpellings() {
        let paths = [
            "/f/a/b/c", "/f/a-b", "/f/a", "/f/a/./b", "/f/long/../../f/z/child",
            "/f/z", "/f/a", "/f/é/child", "/f/é", "/f", "/f/other",
            "/f/x/y/../../q/r/s", "/f/q", "/f/q/r",
        ]
        func reference(_ values: [String]) -> [String] {
            var keptPaths = Set<String>()
            var kept: [String] = []
            for value in values.sorted(by: { $0.count < $1.count }) {
                let path = PathUtils.normalize(value)
                var ancestor = (path as NSString).deletingLastPathComponent
                var nested = false
                while ancestor.count > 1 {
                    if keptPaths.contains(ancestor) { nested = true; break }
                    ancestor = (ancestor as NSString).deletingLastPathComponent
                }
                if nested || !keptPaths.insert(path).inserted { continue }
                kept.append(value)
            }
            return kept
        }
        // Use distinct lengths so the reference sort is deterministic.
        var seen = Set<Int>()
        let unique = paths.filter { seen.insert($0.count).inserted }
        for count in 0...unique.count {
            let input = Array(unique.suffix(count))
            let actual = PathUtils.outermost(input) { URL(fileURLWithPath: $0) }
            #expect(actual == reference(input))
        }

        let childFirst = ["/f/long/../../f/z/child", "/f/z", "/f/z/another-child"]
        #expect(PathUtils.outermost(childFirst) { URL(fileURLWithPath: $0) } == reference(childFirst))
        let siblings = ["/f/parent/one", "/f/parent/two", "/f/parent-other"]
        #expect(PathUtils.outermost(siblings) { URL(fileURLWithPath: $0) }.count == 3)
        let requests = ["/f/p/child", "/f/p", "/f/p"].map {
            TrashRequest(url: URL(fileURLWithPath: $0), allowedRoot: URL(fileURLWithPath: "/f"))
        }
        #expect(TrashService.removingNested(requests).map(\.url.path) == ["/f/p"])
    }

    @Test func helperRespectsEverySystemProtectionFlag() {
        for flag in [SF_RESTRICTED, SF_NOUNLINK, SF_IMMUTABLE, SF_APPEND] {
            #expect(HelperValidation.isSystemProtected(UInt32(flag)))
            #expect(HelperValidation.isSystemProtected(UInt32(flag | UF_HIDDEN)))
        }
        #expect(!HelperValidation.isSystemProtected(0))
        #expect(!HelperValidation.isSystemProtected(UInt32(UF_HIDDEN | UF_IMMUTABLE)))
        #expect(HelperWire.decodeRequest(Data(#"{"version":3,"operation":{"disableSIP":{}}}"#.utf8)) == nil)
    }

    @Test func workSignalsStillResolveActiveWorkplaces() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let file = try fx.file("~/Projects/app/data.bin")
        let project = file.deletingLastPathComponent()
        let alias = try fx.symlink("/alias", to: project.path)
        #expect(WorkSignals().activity(for: file.path) == nil)
        let signals = WorkSignals(workplaces: [.init(path: project.path, reason: "Working here")])
        #expect(signals.activity(for: file.path) == "Working here")
        #expect(signals.activity(for: alias.appendingPathComponent("data.bin").path) == "Working here")
    }
}
