import Foundation
import Testing
@testable import HousekeepingCore

@Suite("Project protection review regressions")
struct ProjectProtectionReviewTests {
    @Test(arguments: ["-1", "-100", "invalid", "999999999999999999999"])
    func invalidDockerContentLengthsAreRejected(_ value: String) {
        let response = Data("HTTP/1.1 200 OK\r\nContent-Length: \(value)\r\n\r\n[]".utf8)
        #expect(DockerSocket.body(of: response, complete: false) == nil)
        #expect(DockerSocket.body(of: response, complete: true) == nil)
    }

    @Test func emptyDockerContentLengthIsAccepted() {
        let response = Data("HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n".utf8)
        #expect(DockerSocket.body(of: response, complete: false) == Data())
    }

    @Test func descendantsOfDeveloperArtefactsPreserveGitRepositories() throws {
        let fx = try Fixture(); defer { fx.remove() }
        try CleanupProjectTests.node(fx, "~/Projects/app")
        try fx.file("~/Projects/app/node_modules/local/.git/HEAD")
        try fx.file("~/Projects/app/node_modules/worktree/.git", contents: Data("gitdir: /synthetic\n".utf8))
        try fx.file("~/Projects/app/node_modules/plain/index.js")
        try fx.file("~/Projects/app/.git/HEAD")

        let service = ProjectProtectionFixture.trash(fx)
        let blocked = [
            "~/Projects/app/node_modules/local",
            "~/Projects/app/node_modules/local/.git",
            "~/Projects/app/node_modules/local/.git/HEAD",
            "~/Projects/app/node_modules/worktree/.git",
        ]
        for path in blocked {
            let outcome = service.moveToTrash([ProjectProtectionFixture.request(fx, path)], module: .spaceLens)
            #expect(outcome.moved.isEmpty && outcome.failures.count == 1, "\(path)")
            #expect(FileManager.default.fileExists(atPath: fx.resolve(path).path))
            if !outcome.moved.isEmpty { _ = service.undo(batch: outcome.batch) }
        }
        let plain = fx.resolve("~/Projects/app/node_modules/plain")
        #expect(throws: Never.self) {
            try PathGuardTests.makeGuard(fx).validate(plain, within: plain.deletingLastPathComponent())
        }
    }

    @Test(arguments: ["do_not_delete", "Do-Not-Delete", ".HouseKeeper-Keep"])
    func ancestorMarkersAreDetectedRegardlessOfCase(_ marker: String) throws {
        let fx = try Fixture(); defer { fx.remove() }
        let file = try fx.file("~/Projects/kept/nested/file.bin")
        let folder = fx.resolve("~/Projects/kept")
        let guardrail = PathGuardTests.makeGuard(fx)
        #expect(guardrail.allows(file, within: file.deletingLastPathComponent()))

        let created = try fx.file("~/Projects/kept/\(marker)")
        // Check directory enumeration directly as well, because the default test volume ignores case.
        #expect(ProtectionDirectoryCache.shared.read(folder.path).keepMarker)
        #expect(ProjectProtection.ancestorMarker(for: file.path, roots: fx.roots) == ProjectProtection.keepReason)
        let service = ProjectProtectionFixture.trash(fx)
        let outcome = service.moveToTrash([TrashRequest(url: file, allowedRoot: file.deletingLastPathComponent())],
                                          module: .myClutter)
        #expect(outcome.moved.isEmpty && outcome.failures.count == 1)
        if !outcome.moved.isEmpty { _ = service.undo(batch: outcome.batch) }

        try FileManager.default.removeItem(at: created)
        #expect(guardrail.allows(file, within: file.deletingLastPathComponent()))
    }

    @Test(arguments: ["App.xcodeproj", "App.xcworkspace", ".idea", "Dockerfile", "compose.yaml",
                      "compose.yml", "docker-compose.yml", "docker-compose.yaml"])
    func bundleAndDeveloperMarkersIdentifyProjects(_ marker: String) async throws {
        let fx = try Fixture(); defer { fx.remove() }
        let project = try fx.dir("~/Projects/app")
        #expect(!ProjectProtection.isProjectFolder(project.path))
        if ["App.xcodeproj", "App.xcworkspace", ".idea"].contains(marker) {
            try fx.dir("~/Projects/app/\(marker)")
        } else {
            try fx.file("~/Projects/app/\(marker)")
        }
        #expect(ProjectProtection.isProjectFolder(project.path))
        try fx.file("~/Projects/app/vendor/local/.git/HEAD")
        let vendor = fx.resolve("~/Projects/app/vendor")
        #expect(throws: PathGuardError.self) {
            try PathGuardTests.makeGuard(fx).validate(vendor, within: project)
        }

        let data = ClutterTest.random(8_000)
        try fx.file("~/Projects/app/src/a.bin", contents: data)
        try fx.file("~/Projects/app/src/b.bin", contents: data)
        let report = await ClutterTest.scanner(fx, target: fx.resolve("~/Projects")).scan(progress: ScanProgress())
        let item = try #require(report.result.allItems.first {
            $0.url.path == fx.resolve("~/Projects/app/src/a.bin").path
        })
        #expect(item.project == project.path)
    }

    @Test(arguments: [
        #"{"cleanup":"damaged"}"#,
        #"{"reduceMotion":"damaged"}"#,
        #"{"lastSmartCare":"not a date"}"#,
        "not json",
    ])
    func anyCorruptedSettingsPreventRemovalAfterLoading(_ contents: String) throws {
        let fx = try Fixture(); defer { fx.remove() }
        let file = try fx.file("~/Library/Caches/example/cache.bin")
        let settings = fx.roots.appData.appendingPathComponent("settings.json")
        var valid = AppSettings()
        valid.lastSmartCare = Date(timeIntervalSince1970: 1_800_000_000)
        try JSONFile.save(valid, to: settings)
        let guardrail = PathGuardTests.makeGuard(fx)
        #expect(guardrail.allows(file, within: file.deletingLastPathComponent()))

        let damaged = Data(contents.utf8)
        try damaged.write(to: settings, options: .atomic)
        #expect(!guardrail.allows(file, within: file.deletingLastPathComponent()))

        let store = SettingsStore(roots: fx.roots)
        #expect(store.lastError != nil)
        store.update { $0.playSounds = false }
        #expect(try Data(contentsOf: settings) == damaged)
        let service = ProjectProtectionFixture.trash(fx)
        let outcome = service.moveToTrash([TrashRequest(url: file, allowedRoot: file.deletingLastPathComponent())],
                                          module: .cleanup)
        #expect(outcome.moved.isEmpty && outcome.failures.count == 1)
        if !outcome.moved.isEmpty { _ = service.undo(batch: outcome.batch) }

        try JSONFile.save(valid, to: settings)
        #expect(guardrail.allows(file, within: file.deletingLastPathComponent()))
    }

    @Test func wildcardProjectRequirementsProduceRebuildHints() async throws {
        let fx = try Fixture(); defer { fx.remove() }
        try fx.dir("~/Projects/mac/Mac.xcodeproj")
        try fx.file("~/Projects/dotnet/App.csproj")
        try fx.file("~/Projects/python/main.py")
        try fx.file("~/Projects/plain/readme.txt")

        #expect(ProjectAnnotations.rebuildHint(for: fx.resolve("~/Projects/mac/DerivedData/Build").path,
                                               project: fx.resolve("~/Projects/mac").path)
                == "Xcode rebuilds on next build")
        #expect(ProjectAnnotations.rebuildHint(for: fx.resolve("~/Projects/dotnet/obj").path,
                                               project: fx.resolve("~/Projects/dotnet").path)
                == "Rebuilds with dotnet build")
        #expect(ProjectAnnotations.rebuildHint(for: fx.resolve("~/Projects/python/__pycache__").path,
                                               project: fx.resolve("~/Projects/python").path)
                == "Rebuilds on next tool run")
        #expect(ProjectAnnotations.rebuildHint(for: fx.resolve("~/Projects/plain/obj").path,
                                               project: fx.resolve("~/Projects/plain").path) == nil)

        let data = ClutterTest.random(8_000)
        try fx.file("~/Projects/dotnet/obj/a.bin", contents: data)
        try fx.file("~/Projects/dotnet/obj/b.bin", contents: data)
        let report = await ClutterTest.scanner(fx, target: fx.resolve("~/Projects")).scan(progress: ScanProgress())
        let item = try #require(report.result.allItems.first {
            $0.url.path == fx.resolve("~/Projects/dotnet/obj/a.bin").path
        })
        #expect(item.project == fx.resolve("~/Projects/dotnet").path)
        #expect(item.rebuildHint == "Part of obj, which rebuilds with dotnet build")
    }

    /// A scan shares answers between items with the same enclosing folders; every verdict must match a fresh check.
    @Test func batchMemoGivesTheSameVerdictsAsFreshChecks() throws {
        let fx = try Fixture(); defer { fx.remove() }
        try ProjectProtectionFixture.plant(fx)
        let pathGuard = PathGuardTests.makeGuard(fx)
        let root = try #require(PathUtils.realPath(fx.root.path))
        var paths: [String] = []
        let walk = try #require(FileManager.default.enumerator(atPath: root))
        while let relative = walk.nextObject() as? String { paths.append(root + "/" + relative) }
        try #require(paths.count > 40)
        func verdict(_ path: String, _ memo: ProtectionScanMemo?) -> String {
            do {
                return try pathGuard.validate(URL(fileURLWithPath: path), withinReal: root, checkDescendants: false,
                                              memo: memo).path
            } catch { return "\(error)" }
        }
        let fresh = paths.map { verdict($0, nil) }
        #expect(Set(fresh).count > 10)
        for order in [paths, paths.reversed()] {
            let memo = ProtectionScanMemo()
            let shared = Dictionary(uniqueKeysWithValues: order.map { ($0, verdict($0, memo)) })
            #expect(paths.map { shared[$0] } == fresh)
        }
    }
}
