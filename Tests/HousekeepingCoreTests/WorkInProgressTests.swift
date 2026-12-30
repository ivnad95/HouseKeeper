import Foundation
import Testing
@testable import HousekeepingCore

/// M24: nothing of a project the user is working on right now is ticked or moved.
@Suite("Work in progress")
struct WorkInProgressTests {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    static func lsof(_ fx: Fixture) -> String {
        let home = fx.home.path
        return """
        p1
        cloginwindow
        fcwd
        n/
        p2
        czsh
        fcwd
        n\(home)
        p3
        czsh
        fcwd
        n\(home)/Developer
        p4
        czsh
        fcwd
        n\(home)/Developer/app
        p5
        cnode
        fcwd
        n\(home)/Developer/app
        p6
        cnode
        fcwd
        n\(home)/Documents/ChatGPT/pwa
        p7
        cQuickLookUIService
        fcwd
        n\(home)/Library/Containers/com.apple.quicklook/Data
        p8
        czsh
        fcwd
        n\(fx.root.path)/Volumes/Work/proj
        p9
        czsh
        fcwd
        n\(fx.root.path)/private/tmp
        p10
        cCursor Helper (Plugin)
        fcwd
        n\(home)/Developer/cursor-app
        p11
        czsh
        fcwd
        n\(home)/Developer/gone (deleted)

        """
    }

    @Test func workingDirectoriesBecomeWorkplacesOnlyWherePeopleWork() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let places = WorkInProgress.workplaces(fromLsof: Self.lsof(fx), roots: fx.roots)
        let byPath = Dictionary(uniqueKeysWithValues: places.map { ($0.path, $0.reason) })
        #expect(byPath[fx.resolve("~/Developer/app").path] == "A terminal is open in it") // first command wins
        #expect(byPath[fx.resolve("~/Documents/ChatGPT/pwa").path] == "node is running in it")
        #expect(byPath[fx.resolve("/Volumes/Work/proj").path] == "A terminal is open in it")
        #expect(byPath[fx.resolve("~/Developer/cursor-app").path] == "Open in Cursor")
        #expect(places.count == 4, "\(places)") // not /, home, ~/Developer, ~/Library, /private/tmp, a deleted folder
    }

    @Test func editorWorkspacesOpenedRecentlyCount() throws {
        let fx = try Fixture(); defer { fx.remove() }
        try fx.dir("~/Developer/app")
        try fx.dir("~/Developer/old")
        try fx.dir("~/Developer/multi")
        func storage(_ app: String, _ id: String, _ json: String, daysAgo: Double) throws {
            let folder = fx.resolve("~/Library/Application Support/\(app)/User/workspaceStorage/\(id)")
            try fx.file("~/Library/Application Support/\(app)/User/workspaceStorage/\(id)/workspace.json",
                        contents: Data(json.utf8))
            let date = Self.now.addingTimeInterval(-daysAgo * 86_400)
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: folder.path)
        }
        let app = fx.resolve("~/Developer/app").path
        try storage("Cursor", "a1", #"{"folder":"file://\#(app)"}"#, daysAgo: 0.2)
        try storage("Code", "b2", #"{"folder":"file://\#(fx.resolve("~/Developer/old").path)"}"#, daysAgo: 9)
        try storage("Windsurf", "c3", #"{"workspace":"file://\#(fx.resolve("~/Developer/multi/all.code-workspace").path)"}"#,
                    daysAgo: 1.5)
        let places = WorkInProgress.editorWorkplaces(roots: fx.roots, now: Self.now)
        let byPath = Dictionary(uniqueKeysWithValues: places.map { ($0.path, $0.reason) })
        #expect(byPath[app] == "Opened in Cursor today")
        #expect(byPath[fx.resolve("~/Developer/multi").path] == "Opened in Windsurf yesterday")
        #expect(byPath[fx.resolve("~/Developer/old").path] == nil)
        #expect(places.count == 2)
    }

    @Test func xcodeProjectsOpenedRecentlyCount() throws {
        let fx = try Fixture(); defer { fx.remove() }
        try fx.dir("~/Developer/app/App.xcodeproj")
        try fx.dir("~/Developer/pkg")
        func derived(_ name: String, workspace: String, daysAgo: Double) throws {
            let plist: [String: Any] = ["WorkspacePath": workspace,
                                        "LastAccessedDate": Self.now.addingTimeInterval(-daysAgo * 86_400)]
            let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            try fx.file("~/Library/Developer/Xcode/DerivedData/\(name)/info.plist", contents: data)
        }
        try derived("App-abc", workspace: fx.resolve("~/Developer/app/App.xcodeproj").path, daysAgo: 3)
        try derived("pkg-def", workspace: fx.resolve("~/Developer/pkg").path, daysAgo: 0)
        try derived("Old-ghi", workspace: fx.resolve("~/Developer/old").path, daysAgo: 30)
        let places = WorkInProgress.editorWorkplaces(roots: fx.roots, now: Self.now)
        let byPath = Dictionary(uniqueKeysWithValues: places.map { ($0.path, $0.reason) })
        #expect(byPath[fx.resolve("~/Developer/app").path] == "Opened in Xcode 3 days ago")
        #expect(byPath[fx.resolve("~/Developer/pkg").path] == "Opened in Xcode today")
        #expect(places.count == 2)
    }

    @Test func activityMatchesInsideEqualAndParentPaths() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let app = fx.resolve("~/Developer/app").path
        let signals = WorkSignals(workplaces: [.init(path: app, reason: "Open in Cursor")])
        #expect(signals.activity(for: app + "/node_modules") == "Open in Cursor")
        #expect(signals.activity(for: app) == "Open in Cursor")
        #expect(signals.activity(for: app.uppercased()) == "Open in Cursor") // case-insensitive disks
        #expect(signals.activity(for: fx.resolve("~/Developer").path) == "Open in Cursor") // holds the workplace
        #expect(signals.activity(for: fx.resolve("~/Developer/app-2").path) == nil)
        #expect(signals.activity(for: fx.resolve("~/Developer/other/node_modules").path) == nil)
        #expect(WorkSignals().activity(for: app) == nil)
    }

    @Test func heldBackItemsExplainThemselves() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let app = fx.resolve("~/Developer/app")
        let signals = WorkSignals(workplaces: [.init(path: app.path, reason: "A terminal is open in it")])
        func item(_ url: URL, project: String? = nil) -> ScanItem {
            var item = ScanItem(url: url, allowedRoot: url.deletingLastPathComponent(), allocatedSize: 1, logicalSize: 1,
                                category: "x", risk: .safe, isDirectory: true, canTrash: true)
            item.project = project
            return item
        }
        let derived = fx.resolve("~/Library/Developer/Xcode/DerivedData/App-abc")
        let held = WorkInProgress.heldBack([item(app.appendingPathComponent("node_modules")),
                                            item(derived, project: app.path),
                                            item(fx.resolve("~/Library/Caches/com.example"))], signals: signals)
        #expect(held.map(\.item.url.path) == [app.appendingPathComponent("node_modules").path, derived.path])
        #expect(held.first?.reason == "A terminal is open in it, so this was left in place. Close it and try again.")
        #expect(WorkInProgress.note("Open in Cursor") == "Open in Cursor · not ticked")
    }

    @Test func snapshotAsksLsofForWorkingDirectoriesOnly() async throws {
        let fx = try Fixture(); defer { fx.remove() }
        let output = Self.lsof(fx)
        let runner = RecordingCommandRunner { _, _ in CommandResult(status: 0, stdout: output, stderr: "") }
        let signals = await WorkInProgress.snapshot(roots: fx.roots, runner: runner, now: Self.now)
        let call = try #require(runner.calls.first)
        #expect(call[0] == "/usr/sbin/lsof")
        #expect(call.contains("cwd") && call.contains("-F") && call.contains("pcn") && call.contains("-n"))
        #expect(signals.workplaces.count == 4)
    }

    @Test func aFailingLsofLeavesNoSignals() async throws {
        let fx = try Fixture(); defer { fx.remove() }
        let runner = RecordingCommandRunner { _, _ in CommandResult(status: 1, stdout: "", stderr: "lsof: no") }
        let signals = await WorkInProgress.snapshot(roots: fx.roots, runner: runner, now: Self.now)
        #expect(signals.isEmpty)
    }

    @Test func cleanupNeverTicksDependenciesOfAProjectBeingWorkedOn() async throws {
        let fx = try Fixture(); defer { fx.remove() }
        try CleanupProjectTests.node(fx, "~/Developer/busy-app")
        try CleanupProjectTests.node(fx, "~/Developer/idle-app")
        for path in ["~/Developer/busy-app", "~/Developer/idle-app"] { try CleanupProjectTests.ageTree(fx, path, days: 90) }
        let work = WorkSignals(workplaces: [.init(path: fx.resolve("~/Developer/busy-app").path,
                                                  reason: "A terminal is open in it")])
        let result = await CleanupDeveloperTests.scan(fx, options: CleanupOptions(now: CleanupDeveloperTests.now, work: work))
        let found = try CleanupProjectTests.items(result, CleanupCatalog.projectDependencies)
        let busy = try #require(found[fx.resolve("~/Developer/busy-app/node_modules").path])
        #expect(busy.risk == .review && !busy.selected && busy.detail == "A terminal is open in it · not ticked")
        let idle = try #require(found[fx.resolve("~/Developer/idle-app/node_modules").path])
        #expect(idle.risk == .review && !idle.selected && idle.canTrash && idle.cleaningTier == .advanced)
    }

    @Test func xcodeBuildDataKnowsItsProject() async throws {
        let fx = try Fixture(); defer { fx.remove() }
        let project = fx.resolve("~/Developer/app/App.xcodeproj").path
        try fx.dir("~/Developer/app/App.xcodeproj")
        let plist: [String: Any] = ["WorkspacePath": project, "LastAccessedDate": Date().addingTimeInterval(-60 * 86_400)]
        try fx.file("~/Library/Developer/Xcode/DerivedData/App-abc/info.plist",
                    contents: try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0))
        try fx.file("~/Library/Developer/Xcode/DerivedData/App-abc/Build/x.o", bytes: 9_000)
        try CleanupProjectTests.ageTree(fx, "~/Library/Developer/Xcode/DerivedData/App-abc", days: 60)
        let work = WorkSignals(workplaces: [.init(path: fx.resolve("~/Developer/app").path, reason: "Open in Xcode")])
        let result = await CleanupDeveloperTests.scan(fx, options: CleanupOptions(now: Date(), work: work))
        let found = try CleanupProjectTests.items(result, CleanupCatalog.xcodeBuildData)
        let item = try #require(found[fx.resolve("~/Library/Developer/Xcode/DerivedData/App-abc").path])
        #expect(item.project == project)
        #expect(item.risk == .review && item.detail == "Open in Xcode · not ticked")
    }
}

/// A runner whose `lsof` comes back too late, with real workplaces in its answer.
private struct SlowRunner: CommandRunning {
    let output: String
    func run(_ executable: String, _ arguments: [String]) async throws(CommandError) -> CommandResult {
        try? await Task.sleep(for: .milliseconds(600))
        return CommandResult(status: 0, stdout: output, stderr: "")
    }
}

extension WorkInProgressTests {
    @Test func aSlowLsofIsGivenUpAfterTheTimeout() async throws {
        let fx = try Fixture(); defer { fx.remove() }
        // Both sides sleep on the same clock, so the 200 ms deadline wins even on a loaded machine; the empty result
        // proves it (the runner's answer holds four workplaces). No wall-clock assertion: the parallel suite makes
        // those flaky.
        let signals = await WorkInProgress.snapshot(roots: fx.roots, runner: SlowRunner(output: Self.lsof(fx)),
                                                   now: Self.now, timeout: .milliseconds(200))
        #expect(signals.isEmpty)
        // The late finish lands while the test is still alive: a second resume of the continuation would trap here.
        try await Task.sleep(for: .seconds(1))
    }
}

extension WorkInProgressTests {
    @Test func developerProcessesProtectTheirEnclosingProjects() async throws {
        let fx = try Fixture(); defer { fx.remove() }
        try fx.file("~/Projects/flutter/pubspec.yaml")
        try fx.file("~/Projects/flutter/lib/main.dart")
        try fx.file("~/Projects/flutter/android/settings.gradle")
        try fx.file("~/Projects/android/settings.gradle.kts")
        try fx.file("~/Projects/android/app/build.gradle.kts")
        try ProjectProtectionFixture.text(fx, "~/Projects/rust/Cargo.toml", "[workspace]\nmembers = [\"crates/core\"]\n")
        try ProjectProtectionFixture.text(fx, "~/Projects/rust/crates/core/Cargo.toml", "[package]\nname = \"core\"\n")
        try fx.file("~/Projects/docker/compose.yaml")
        try fx.dir("~/Projects/docker/service")
        try fx.file("~/Projects/idea/.idea/workspace.xml")
        try fx.file("~/home-flutter/pubspec.yaml")

        let cases: [(String, String, String, String)] = [
            ("dart", "~/Projects/flutter/android", "~/Projects/flutter", "Dart is running in it"),
            ("studio", "~/Projects/android/app", "~/Projects/android", "Open in Android Studio"),
            ("cargo", "~/Projects/rust/crates/core", "~/Projects/rust", "Cargo is running in it"),
            ("docker-compose", "~/Projects/docker/service", "~/Projects/docker", "Docker is running in it"),
            ("fsnotifier", "~/Projects/idea/.idea", "~/Projects/idea", "Open in JetBrains"),
            ("flutter", "~/home-flutter", "~/home-flutter", "Flutter is running in it"),
        ]
        let output = cases.enumerated().map { index, c in
            "p\(index + 1)\nc\(c.0)\nfcwd\nn\(fx.resolve(c.1).path)\n"
        }.joined() + "p99\ncflutter\nfcwd\nn\(fx.home.path)\n"
        let runner = RecordingCommandRunner { _, _ in CommandResult(status: 0, stdout: output, stderr: "") }
        let signals = await WorkInProgress.snapshot(roots: fx.roots, runner: runner, now: Self.now)
        let found = Dictionary(uniqueKeysWithValues: signals.workplaces.map { ($0.path, $0.reason) })
        for c in cases { #expect(found[fx.resolve(c.2).path] == c.3, "\(c.0): \(found)") }
        #expect(signals.workplaces.count == cases.count)
    }

    @Test(arguments: [
        ("studio", "Open in Android Studio"), ("Studio", "Open in Android Studio"),
        ("Android Studio", "Open in Android Studio"), ("Android Studio Preview", "Open in Android Studio"),
        ("studio Helper", "Open in Android Studio"),
        ("studiolink", "studiolink is running in it"),
        ("idea", "Open in IntelliJ IDEA"), ("rustrover", "Open in RustRover"),
    ])
    func ideProcessesAreNamed(command: String, reason: String) {
        #expect(WorkInProgress.processReason(command) == reason)
    }

    @Test func everyJetBrainsProductFolderAndEscapedPathIsRead() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let products = [
            ("JetBrains/IntelliJIdea2025.2", "IntelliJ IDEA"), ("JetBrains/IdeaIC2025.2", "IntelliJ IDEA"),
            ("JetBrains/PyCharmCE2025.1", "PyCharm"), ("JetBrains/WebStorm2025.1", "WebStorm"),
            ("JetBrains/GoLand2025.1", "GoLand"), ("JetBrains/CLion2025.1", "CLion"),
            ("JetBrains/PhpStorm2025.1", "PhpStorm"), ("JetBrains/Rider2025.1", "Rider"),
            ("JetBrains/RubyMine2025.1", "RubyMine"), ("JetBrains/DataGrip2025.1", "DataGrip"),
            ("JetBrains/RustRover2025.1", "RustRover"), ("JetBrains/SomethingNew2026.1", "JetBrains"),
            ("Google/AndroidStudio2025.1", "Android Studio"), ("Google/AndroidStudioPreview2025.2", "Android Studio"),
            ("AndroidStudio4.1", "Android Studio"),
        ]
        let opened = Int64(Self.now.addingTimeInterval(-3_600).timeIntervalSince1970 * 1000)
        for (index, product) in products.enumerated() {
            // An ampersand, an apostrophe and a numeric character reference, as the IDEs write them.
            try fx.dir("~/Projects/R&D 'é' \(index)")
            try ProjectProtectionFixture.text(fx, "~/Library/Application Support/\(product.0)/options/recentProjects.xml", """
                <application><component name="RecentProjectsManager"><option name="additionalInfo"><map>
                <entry key="$USER_HOME$/Projects/R&amp;D &apos;&#233;&apos; \(index)"><value><RecentProjectMetaInfo>
                <option name="activationTimestamp" value="\(opened)" /></RecentProjectMetaInfo></value></entry>
                </map></option></component></application>
                """)
        }
        let places = WorkInProgress.editorWorkplaces(roots: fx.roots, now: Self.now)
        #expect(places.count == products.count)
        let found = Dictionary(places.map { ($0.path, $0.reason) }, uniquingKeysWith: { first, _ in first })
        for (index, product) in products.enumerated() {
            #expect(found[fx.resolve("~/Projects/R&D 'é' \(index)").path] == "Opened in \(product.1) today", "\(product.0)")
        }
    }

    @Test func jetBrainsAndAndroidStudioRecentProjectsUseTheirOwnDates() throws {
        let fx = try Fixture(); defer { fx.remove() }
        func millis(_ days: Double) -> Int64 {
            Int64(Self.now.addingTimeInterval(-days * 86_400).timeIntervalSince1970 * 1000)
        }
        for name in ["idea", "old", "android", "rust", "broken"] { try fx.dir("~/Projects/\(name)") }
        try ProjectProtectionFixture.text(fx,
            "~/Library/Application Support/JetBrains/IntelliJIdea2025.2/options/recentProjects.xml", """
            <application><component name="RecentProjectsManager"><option name="additionalInfo"><map>
            <entry key="$USER_HOME$/Projects/idea"><value><RecentProjectMetaInfo opened="true">
            <option name="activationTimestamp" value="\(millis(1))" /></RecentProjectMetaInfo></value></entry>
            <entry key="$USER_HOME$/Projects/old"><value><RecentProjectMetaInfo>
            <option name="activationTimestamp" value="\(millis(30))" /></RecentProjectMetaInfo></value></entry>
            <entry key="$USER_HOME$"><value><RecentProjectMetaInfo /></value></entry>
            </map></option></component></application>
            """)
        try ProjectProtectionFixture.text(fx,
            "~/Library/Application Support/Google/AndroidStudio2025.1/options/recentProjects.xml", """
            <application><component name="RecentProjectsManager"><option name="additionalInfo"><map>
            <entry key="\(fx.resolve("~/Projects/android").path)"><value><RecentProjectMetaInfo>
            <option name="activationTimestamp" value="\(millis(2))" /></RecentProjectMetaInfo></value></entry>
            </map></option></component></application>
            """)
        let rust = try ProjectProtectionFixture.text(fx,
            "~/Library/Application Support/JetBrains/RustRover2025.1/options/recentProjects.xml", """
            <application><component name="RecentProjectsManager"><option name="recentPaths"><list>
            <option value="$USER_HOME$/Projects/rust" />
            </list></option></component></application>
            """)
        try FileManager.default.setAttributes([.modificationDate: Self.now], ofItemAtPath: rust.path)
        try ProjectProtectionFixture.text(fx,
            "~/Library/Application Support/JetBrains/PyCharm2025.1/options/recentProjects.xml",
            "<application><entry key=\"$USER_HOME$/Projects/broken\">")

        let places = WorkInProgress.editorWorkplaces(roots: fx.roots, now: Self.now)
        let found = Dictionary(uniqueKeysWithValues: places.map { ($0.path, $0.reason) })
        #expect(found[fx.resolve("~/Projects/idea").path] == "Open in IntelliJ IDEA")
        #expect(found[fx.resolve("~/Projects/android").path] == "Opened in Android Studio 2 days ago")
        #expect(found[fx.resolve("~/Projects/rust").path] == "Opened in RustRover today")
        #expect(places.count == 3, "\(places)")
    }

    @Test func dockerContainersProtectComposeProjectsAndBindMounts() throws {
        let fx = try Fixture(); defer { fx.remove() }
        for name in ["compose", "dev", "mounted", "stopped"] { try fx.dir("~/Projects/\(name)") }
        let config = try fx.file("~/Projects/config/nginx.conf")
        let containers: [[String: Any]] = [
            ["State": "running", "Labels": [
                "com.docker.compose.project.working_dir": fx.resolve("~/Projects/compose").path,
            ]],
            ["State": "running", "Labels": [
                "devcontainer.local_folder": fx.resolve("~/Projects/dev").path,
            ]],
            ["State": "paused", "Mounts": [
                ["Type": "bind", "Source": fx.resolve("~/Projects/mounted").path],
                ["Type": "bind", "Source": config.path],
                ["Type": "bind", "Source": fx.home.path],
                ["Type": "volume", "Source": fx.resolve("~/Projects/volume").path],
            ]],
            ["State": "exited", "Labels": [
                "com.docker.compose.project.working_dir": fx.resolve("~/Projects/stopped").path,
            ]],
        ]
        let data = try JSONSerialization.data(withJSONObject: containers)
        let places = WorkInProgress.dockerWorkplaces(from: data, context: "local", areas: ProjectAreas(roots: fx.roots))
        #expect(Set(places.map(\.path)) == Set(["compose", "dev", "mounted", "config"].map {
            fx.resolve("~/Projects/\($0)").path
        }))
        #expect(places.allSatisfy { $0.reason == "Used by a running Docker container (local)" })
        #expect(WorkInProgress.dockerWorkplaces(from: Data("invalid".utf8), context: "local",
                                                areas: ProjectAreas(roots: fx.roots)).isEmpty)
    }

    @Test func dockerResponsesSupportLengthDelimitedAndChunkedBodies() {
        let plain = Data("HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\n[]".utf8)
        #expect(DockerSocket.body(of: plain, complete: false) == Data("[]".utf8))
        let chunked = Data("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n1\r\n[\r\n1\r\n]\r\n0\r\n\r\n".utf8)
        #expect(DockerSocket.body(of: chunked, complete: false) == Data("[]".utf8))
        let closing = Data("HTTP/1.0 200 OK\r\n\r\n[]".utf8)
        #expect(DockerSocket.body(of: closing, complete: false) == nil)
        #expect(DockerSocket.body(of: closing, complete: true) == Data("[]".utf8))
        let failed = Data("HTTP/1.1 500 Error\r\nContent-Length: 2\r\n\r\n[]".utf8)
        #expect(DockerSocket.body(of: failed, complete: true) == nil)
    }

    @Test func fixtureDockerDiscoveryIgnoresRemoteAndExternalContexts() async throws {
        let fx = try Fixture(); defer { fx.remove() }
        for (index, host) in ["ssh://example.invalid", "tcp://127.0.0.1:2375", "unix:///var/run/docker.sock"].enumerated() {
            let data = try JSONSerialization.data(withJSONObject: [
                "Name": "context-\(index)", "Endpoints": ["docker": ["Host": host]],
            ])
            try fx.file("~/ .docker".replacingOccurrences(of: " ", with: "") + "/contexts/meta/\(index)/meta.json",
                        contents: data)
        }
        #expect(WorkInProgress.dockerEndpoints(roots: fx.roots).isEmpty)
        let places = await WorkInProgress.dockerWorkplaces(roots: fx.roots, timeout: .seconds(1))
        #expect(places.isEmpty)

        for path in ["~/.docker/contexts/meta/0/meta.json", "~/.docker/config.json",
                     "~/.cargo/credentials.toml", "~/.android/avd/Pixel/config.ini"] {
            let file = try fx.file(path)
            #expect(!PathGuardTests.makeGuard(fx).allows(file, within: file.deletingLastPathComponent()), "\(path)")
        }
    }
}
