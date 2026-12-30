import Darwin
import Foundation
import os
import Testing
@testable import HousekeepingCore

@Suite("FileWalker")
struct FileWalkerTests {
    @Test func measuresAllocatedSizesRecursively() throws {
        let fx = try Fixture(); defer { fx.remove() }
        try fx.file("/data/a.bin", bytes: 10_000)
        try fx.file("/data/sub/b.bin", bytes: 5_000)
        try fx.file("/data/sub/deeper/c.bin", bytes: 1)
        let totals = FileWalker().measure(fx.resolve("/data"))
        #expect(totals.files == 3)
        #expect(totals.logical == 15_001)
        #expect(totals.allocated >= totals.logical)
        #expect(totals.allocated % 4096 == 0)
        #expect(totals.directories == 3)
        #expect(totals.rootError == 0)
        #expect(totals.isDirectory)
    }

    @Test func emptyFolderIsZero() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let empty = try fx.dir("/empty")
        let totals = FileWalker().measure(empty)
        #expect(totals.files == 0 && totals.allocated == 0 && totals.rootError == 0)
    }

    @Test func singleFileRoot() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let file = try fx.file("/one.bin", bytes: 3_000)
        let totals = FileWalker().measure(file)
        #expect(totals.files == 1 && totals.logical == 3_000 && !totals.isDirectory)
    }

    @Test func missingRootReportsENOENT() throws {
        let fx = try Fixture(); defer { fx.remove() }
        #expect(FileWalker().measure(fx.resolve("/nope")).rootError == ENOENT)
    }

    @Test func symlinksAreNotFollowed() throws {
        let fx = try Fixture(); defer { fx.remove() }
        try fx.file("/outside/big.bin", bytes: 1_000_000)
        try fx.dir("/scan")
        try fx.symlink("/scan/link-to-dir", to: fx.resolve("/outside").path)
        try fx.symlink("/scan/link-to-file", to: fx.resolve("/outside/big.bin").path)
        let totals = FileWalker().measure(fx.resolve("/scan"))
        #expect(totals.logical < 1_000) // only the two link entries themselves
        #expect(totals.files == 2)
    }

    @Test func symlinkedRootIsNotFollowed() throws {
        let fx = try Fixture(); defer { fx.remove() }
        try fx.file("/outside/big.bin", bytes: 1_000_000)
        let link = try fx.symlink("/scan-link", to: fx.resolve("/outside").path)
        let totals = FileWalker().measure(link)
        #expect(totals.logical < 1_000)
        #expect(!totals.isDirectory)
    }

    @Test func hardLinksCountOnce() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let original = try fx.file("/h/a.bin", bytes: 50_000)
        try FileManager.default.linkItem(at: original, to: fx.resolve("/h/b.bin"))
        let totals = FileWalker().measure(fx.resolve("/h"))
        #expect(totals.files == 1)
        #expect(totals.logical == 50_000)
    }

    @Test func permissionDeniedSubfolderIsCountedNotFatal() throws {
        let fx = try Fixture(); defer { fx.remove() }
        try fx.file("/p/ok.bin", bytes: 1_000)
        try fx.file("/p/locked/secret.bin", bytes: 1_000)
        fx.lock(fx.resolve("/p/locked"))
        let totals = FileWalker().measure(fx.resolve("/p"))
        #expect(totals.unreadable == 1)
        #expect(totals.files == 1)
        #expect(totals.rootError == 0)
    }

    @Test func permissionDeniedRootReportsError() throws {
        let fx = try Fixture(); defer { fx.remove() }
        try fx.file("/locked/secret.bin", bytes: 1_000)
        fx.lock(fx.resolve("/locked"))
        let totals = FileWalker().measure(fx.resolve("/locked"))
        #expect(PathUtils.isPermissionError(totals.rootError))
    }

    @Test func multipleRootsMeasuredIndependently() throws {
        let fx = try Fixture(); defer { fx.remove() }
        for i in 0..<20 { try fx.file("/m/r\(i)/f.bin", bytes: 1_000 * (i + 1)) }
        try fx.file("/m/r3/x/y/z/deep.bin", bytes: 7)
        let urls = (0..<20).map { fx.resolve("/m/r\($0)") }
        let totals = FileWalker().measure(urls)
        for i in 0..<20 where i != 3 { #expect(totals[i].logical == Int64(1_000 * (i + 1))) }
        #expect(totals[3].logical == 4_007)
    }

    @Test func countOnlyBelowMatchedDirectories() throws {
        let fx = try Fixture(); defer { fx.remove() }
        try fx.file("/mail/acct/INBOX.mbox/Messages/1.emlx", bytes: 9_000)
        try fx.file("/mail/acct/INBOX.mbox/Attachments/1/doc.pdf", bytes: 2_000)
        try fx.file("/mail/acct/Sent.mbox/Attachments/2/x/pic.jpg", bytes: 3_000)
        var walker = FileWalker()
        walker.countOnlyBelowMatches = true
        walker.directoryFilter = { name, _ in name == "Attachments" ? .descendCounting : .descend }
        let totals = walker.measure(fx.resolve("/mail/acct"))
        #expect(totals.logical == 5_000)
        #expect(totals.files == 2)
    }

    @Test func safetyDirectorySearchReportsIncompleteRoot() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let missing = fx.resolve("/does-not-exist")
        let result = FileWalker.searchDirectories(in: missing) { $0.hasSuffix(".photoslibrary") }
        if case .incomplete = result {} else { Issue.record("Missing roots must not be treated as safe") }
    }

    @Test func safetyDirectorySearchReportsUnreadableDescendant() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let root = try fx.dir("/check")
        let blocked = try fx.dir("/check/blocked")
        chmod(blocked.path, 0)
        defer { chmod(blocked.path, 0o755) }
        // A privileged test process may still be able to read mode-000 folders.
        if access(blocked.path, R_OK) != 0 {
            let result = FileWalker.searchDirectories(in: root) { $0.hasSuffix(".photoslibrary") }
            if case .incomplete = result {} else { Issue.record("Unreadable descendants must not be treated as safe") }
        }
    }

    @Test func containsDirectoryStopsEarly() throws {
        let fx = try Fixture(); defer { fx.remove() }
        try fx.file("/pics/2024/Library.photoslibrary/database/x", bytes: 10)
        try fx.file("/docs/a.txt", bytes: 10)
        let isPhotos: @Sendable (String) -> Bool = { $0.lowercased().hasSuffix(".photoslibrary") }
        #expect(FileWalker.containsDirectory(in: fx.resolve("/pics"), where: isPhotos))
        #expect(!FileWalker.containsDirectory(in: fx.resolve("/docs"), where: isPhotos))
    }

    @Test func listingReportsNamesTypesAndErrors() throws {
        let fx = try Fixture(); defer { fx.remove() }
        try fx.file("/l/file.txt", bytes: 10)
        try fx.dir("/l/folder")
        try fx.symlink("/l/link", to: "/etc")
        let entries = try DirectoryListing.list(fx.resolve("/l")).get().sorted { $0.name < $1.name }
        #expect(entries.map(\.name) == ["file.txt", "folder", "link"])
        #expect(entries.map(\.isDirectory) == [false, true, false])
        #expect(entries[2].isSymlink)
        if case .failure(let error) = DirectoryListing.list(fx.resolve("/missing")) {
            #expect(error.code == .ENOENT)
        } else {
            Issue.record("expected ENOENT")
        }
    }

    // MARK: Protection flags on per-directory totals

    @Test(arguments: [1, 40]) // dense and sparse worker totals
    func protectionFlagsStayWithTheirOwnRoot(roots count: Int) throws {
        let fx = try Fixture(); defer { fx.remove() }
        var walker = FileWalker()
        walker.detectsProjectProtection = true
        walker.detectsPhotosLibraries = true
        let urls = try (0..<count).map { index in
            try fx.file("~/r\(index)/a/b/data.bin", bytes: 10)
            return fx.resolve("~/r\(index)")
        }
        try fx.file("~/r0/a/b/DO_NOT_DELETE")
        try fx.file("~/r0/a/.git/HEAD")
        try fx.dir("~/r0/a/Old.photoslibrary")
        // An unreadable folder is still classified by its name, and doesn't lose what was found around it.
        let closed = try fx.dir("~/r0/a/b/closed")
        fx.lock(closed)
        let totals = walker.measure(urls)
        #expect(totals[0].keepMarker && totals[0].nestedGit && totals[0].containsPhotosLibrary)
        #expect(totals[0].unreadable == 1)
        #expect(totals.dropFirst().allSatisfy { !$0.keepMarker && !$0.nestedGit && !$0.containsPhotosLibrary })
        #expect(totals.dropFirst().allSatisfy { $0.files == 1 })
    }

    @Test func protectionFlagsSurviveCancellationInsideAFolder() throws {
        let fx = try Fixture(); defer { fx.remove() }
        try fx.file("~/flat/DO_NOT_DELETE")
        for index in 0..<6_000 { try fx.dir("~/flat/d\(index)") }
        let root = fx.resolve("~/flat")
        // Cancel at the first folder listed after the marker.
        let names = try #require(opendir(root.path).map { stream in
            defer { closedir(stream) }
            var names: [String] = []
            while let entry = readdir(stream) {
                names.append(withUnsafePointer(to: &entry.pointee.d_name) {
                    $0.withMemoryRebound(to: CChar.self, capacity: 1_024) { String(cString: $0) }
                })
            }
            return names
        })
        let marker = try #require(names.firstIndex(of: "DO_NOT_DELETE"))
        let after = try #require(names[(marker + 1)...].first { $0.hasPrefix("d") })
        let progress = ScanProgress()
        let seen = OSAllocatedUnfairLock(initialState: 0)
        var walker = FileWalker(progress: progress)
        walker.threadCount = 1
        walker.detectsProjectProtection = true
        walker.directoryFilter = { name, _ in
            seen.withLock { $0 += 1 }
            if name == after { progress.cancel() }
            return .skip
        }
        let totals = walker.measure(root)
        #expect(seen.withLock { $0 } < 6_000, "The read must have stopped early")
        #expect(totals.keepMarker)
        #expect(totals.rootError == 0 && totals.unreadable == 0)
    }

    /// Mounts a 1 MB image inside the fixture, so it only runs on request.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["HK_MOUNT_TEST"] == "1"))
    func protectionFlagsSurviveMountPoints() throws {
        let fx = try Fixture(); defer { fx.remove() }
        func hdiutil(_ arguments: [String]) throws {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
            process.arguments = arguments
            process.standardOutput = FileHandle.nullDevice
            try process.run()
            process.waitUntilExit()
            try #require(process.terminationStatus == 0)
        }
        let mount = try fx.dir("~/r/Old.photoslibrary")
        let image = fx.root.appendingPathComponent("volume.dmg").path
        try hdiutil(["create", "-quiet", "-size", "1m", "-fs", "HFS+", "-volname", "HKFixture", image])
        try hdiutil(["attach", "-quiet", "-nobrowse", "-mountpoint", mount.path, image])
        defer { try? hdiutil(["detach", "-quiet", "-force", mount.path]) }
        var walker = FileWalker()
        walker.detectsPhotosLibraries = true
        let totals = walker.measure(fx.resolve("~/r"))
        #expect(totals.mountsSkipped == 1 && totals.containsPhotosLibrary)
    }
}
