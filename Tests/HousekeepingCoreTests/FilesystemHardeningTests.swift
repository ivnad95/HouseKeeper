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

    /// Reads one extended attribute on its own, so its position in a longer reply can't be mistaken.
    private func attribute<T: FixedWidthInteger>(_ bit: Int32, of url: URL, as type: T.Type) throws -> T {
        var list = attrlist()
        list.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        list.forkattr = attrgroup_t(bit)
        var buffer = [UInt8](repeating: 0, count: 64)
        let status = buffer.withUnsafeMutableBytes {
            getattrlist(url.path, &list, $0.baseAddress, $0.count, UInt32(FSOPT_ATTR_CMN_EXTENDED | FSOPT_NOFOLLOW))
        }
        try #require(status == 0)
        return try buffer.withUnsafeBytes { raw in
            // The reply holds only its length and the value: no attribute_set_t in between.
            try #require(raw.loadUnaligned(as: UInt32.self) == 4 + UInt32(MemoryLayout<T>.size))
            return raw.loadUnaligned(fromByteOffset: 4, as: T.self)
        }
    }

    @Test func sharingMetadataIsReadFromTheRightOffsets() throws {
        let fx = try Fixture(); defer { fx.remove() }
        try #require(PathUtils.fileSystemType(fx.root.path) == "apfs")
        let data = ClutterTest.random(262_144)
        let alone = try fx.file("~/alone.bin", contents: data)
        let original = try fx.file("~/original.bin", contents: data)
        let clones = ["~/clone-1.bin", "~/clone-2.bin"].map { fx.resolve($0) }
        for clone in clones { try #require(clonefile(original.path, clone.path, 0) == 0) }

        for url in [alone, original] + clones {
            let read = try #require(DuplicateSpace.sharing(of: url.path))
            #expect(read.privateSize == (try attribute(ATTR_CMNEXT_PRIVATESIZE, of: url, as: Int64.self)))
            #expect(read.clone == (try attribute(ATTR_CMNEXT_CLONEID, of: url, as: UInt64.self)))
            #expect(read.flags == (try attribute(ATTR_CMNEXT_EXT_FLAGS, of: url, as: UInt64.self)))
            #expect(read.references == (try attribute(ATTR_CMNEXT_CLONE_REFCNT, of: url, as: UInt32.self)))
        }
        // The values themselves are the ones these files must have.
        let single = try #require(DuplicateSpace.sharing(of: alone.path))
        #expect(single.privateSize == (try scanned(alone)).allocatedSize)
        let family = try ([original] + clones).map { try #require(DuplicateSpace.sharing(of: $0.path)) }
        #expect(Set(family.map(\.clone)).count == 1 && family[0].clone != single.clone)
        #expect(family.allSatisfy { $0.references == 3 && $0.privateSize == 0 })
        #expect(family.allSatisfy { $0.flags & UInt64(EF_SHARES_ALL_BLOCKS) != 0 })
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
        // Pairwise reference: keep a path unless another input is one of its ancestors.
        func reference(_ values: [String]) -> Set<String> {
            let normalised = values.map { PathUtils.normalize(URL(fileURLWithPath: $0).path) }
            var result = Set<String>()
            for path in normalised {
                let nested = normalised.contains { other in
                    other != "/" && other != path && path.hasPrefix(other + "/")
                }
                if !nested { result.insert(path) }
            }
            return result
        }
        // Use distinct lengths so the reference sort is deterministic.
        var seen = Set<Int>()
        let unique = paths.filter { seen.insert($0.count).inserted }
        for count in 0...unique.count {
            let input = Array(unique.suffix(count))
            let actual = PathUtils.outermost(input) { URL(fileURLWithPath: $0) }
            let normalised = actual.map { PathUtils.normalize(URL(fileURLWithPath: $0).path) }
            #expect(Set(normalised) == reference(input))
            #expect(normalised.count == Set(normalised).count)
        }

        let childFirst = ["/f/long/../../f/z/child", "/f/z", "/f/z/another-child"]
        #expect(PathUtils.outermost(childFirst) { URL(fileURLWithPath: $0) } == ["/f/z"])
        let siblings = ["/f/parent/one", "/f/parent/two", "/f/parent-other"]
        #expect(PathUtils.outermost(siblings) { URL(fileURLWithPath: $0) }.count == 3)
        let requests = ["/f/p/child", "/f/p", "/f/p"].map {
            TrashRequest(url: URL(fileURLWithPath: $0), allowedRoot: URL(fileURLWithPath: "/f"))
        }
        #expect(TrashService.removingNested(requests).map(\.url.path) == ["/f/p"])
    }

    @Test func nestedRemovalUsesNormalisedDepth() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let root = try fx.dir("~/Library/Caches")
        let child = try fx.file("~/Library/Caches/z/child.bin", bytes: 8_000)
        let parent = child.deletingLastPathComponent()
        let sibling = try fx.file("~/Library/Caches/z-other/keep.bin", bytes: 8_000)
        let longParent = URL(fileURLWithPath: root.path + "/a-very-long-folder-name/../../Caches/z")
        let duplicateParent = URL(fileURLWithPath: root.path + "/./z")
        #expect(child.path.count < longParent.path.count)
        #expect(PathUtils.normalize(longParent.path) == parent.path)

        let urls = [child, sibling, longParent, duplicateParent, parent]
        let expected = [parent.path, sibling.path]
        #expect(PathUtils.outermost(urls) { $0 }.map(\.path) == expected)
        #expect(PathUtils.outermost(Array(urls.reversed())) { $0 }.map(\.path) == [parent.path, sibling.path])

        let items = urls.map {
            ScanItem(url: $0, allowedRoot: root, allocatedSize: 8_192, logicalSize: 8_000,
                     category: "userCaches", risk: .review, isDirectory: false, canTrash: true)
        }
        #expect(ScanItemFolding.outermost(items).map(\.url.path) == expected)

        let roots = Roots.fromEnvironment(["HK_ROOT": fx.root.path])
        try #require(roots.isOverridden)
        let trash = TrashService(roots: roots)
        let requests = [child, longParent, parent].map { TrashRequest(url: $0, allowedRoot: root) }
        for request in requests {
            try #require(PathUtils.isStrictlyInside(PathUtils.normalize(request.url.path), fx.root.path))
        }
        #expect(TrashService.removingNested(requests).map(\.url.path) == [parent.path])

        let outcome = trash.moveToTrash(requests, module: .cleanup)
        defer {
            _ = trash.undo(batch: outcome.batch)
            for entry in trash.ledger.entries(inBatch: outcome.batch) {
                var info = stat()
                if lstat(entry.trashed, &info) == 0, entry.inode == UInt64(info.st_ino) {
                    try? FileManager.default.removeItem(atPath: entry.trashed)
                }
            }
        }
        #expect(outcome.failures.isEmpty)
        #expect(outcome.moved.count == 1)
        #expect(PathUtils.lstatError(parent.path) != 0)
        #expect(PathUtils.lstatError(sibling.path) == 0)
        #expect(trash.undo(batch: outcome.batch).restored.count == 1)
        #expect(try Data(contentsOf: child).count == 8_000)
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
