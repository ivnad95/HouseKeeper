import Foundation

/// M24: where the user is working right now, so nothing of it is ticked or moved. Two signals, each cheap: the
/// working directories of the user's own processes (a terminal, a dev server, an editor's helper processes), and the
/// folders an editor opened in the last week (VS Code, Cursor, Windsurf, Xcode). Read once per scan and again right
/// before moving (`WorkInProgress.snapshot`); a signal that can't be read is simply absent, never a blocked scan.
///
/// `OpenFiles` (M24b) is a separate pass, not a third signal here: this one says a folder is a project being worked
/// on, which holds even when no file in it is open; that one says a process has a path open right now, which holds
/// even outside any project. Both read `lsof`, but working directories are a line per process and cheap enough for
/// a scan, while open files are tens of thousands of lines and are read at act time only.
public struct WorkSignals: Sendable, Equatable {
    public struct Workplace: Sendable, Equatable, Hashable {
        /// Resolved (`PathUtils.resolvePartially`) and normalised, so a logical path matches a real one.
        public let path: String
        /// "Open in Cursor", "A terminal is open in it", "Opened in Xcode 2 days ago".
        public let reason: String

        public init(path: String, reason: String) {
            self.path = path
            self.reason = reason
        }
    }

    public var workplaces: [Workplace]

    public init(workplaces: [Workplace] = []) { self.workplaces = workplaces }

    public var isEmpty: Bool { workplaces.isEmpty }

    /// Activity in the item itself or in the project it serves.
    public func activity(for item: ScanItem) -> String? {
        guard !workplaces.isEmpty else { return nil }
        if let project = item.project, let reason = activity(for: WorkInProgress.xcodeProjectFolder(project)) {
            return reason
        }
        return activity(for: item.url.path)
    }

    /// Why `path` is being worked on, or nil: it sits in a workplace (or is one), or holds one (a parent folder
    /// chosen in Space Lens). Process workplaces come first, so a live terminal wins over last week's editor.
    /// Siblings don't count: a terminal in `~/Developer/App/web` says nothing about `~/Developer/App/App.xcodeproj`.
    public func activity(for path: String) -> String? {
        guard !workplaces.isEmpty else { return nil }
        let subject = PathUtils.resolvePartially(path).lowercased()
        let subjectASCII = PathUtils.isASCII(subject)
        return workplaces.first {
            let place = $0.path.lowercased()
            let bothASCII = subjectASCII && PathUtils.isASCII(place)
            return PathUtils.isInsideFolded(subject, place, bothASCII: bothASCII)
                || (place != subject && PathUtils.isInsideFolded(place, subject, bothASCII: bothASCII))
        }?.reason
    }
}

public enum WorkInProgress {
    /// An editor workspace opened within this long counts as current work.
    public static let recentWindow: TimeInterval = 7 * 86_400
    public static let lsof = "/usr/sbin/lsof"
    public static let lsofTimeout: Duration = .seconds(3)

    /// Both signals, read now. `runner` runs `lsof` (tests answer with canned output); after `timeout` the process
    /// signal is given up (empty), so a scan or a confirm sheet never waits on a slow `lsof`.
    public static func snapshot(roots: Roots, runner: any CommandRunning, now: Date = Date(),
                                timeout: Duration = lsofTimeout) async -> WorkSignals {
        async let processes = processWorkplaces(roots: roots, runner: runner, timeout: timeout)
        async let containers = dockerWorkplaces(roots: roots, timeout: timeout)
        let editors = await runBlocking { editorWorkplaces(roots: roots, now: now) }
        var seen: Set<String> = []
        let all = (await processes + containers + editors).filter { seen.insert($0.path.lowercased()).inserted }
        return WorkSignals(workplaces: all)
    }

    // MARK: Processes

    /// Working directories only (`-d cwd`), this user's processes, no DNS or port lookups, full command names,
    /// machine-readable: "p<pid>", "c<command>", "f<fd>", "n<path>" lines.
    public static func lsofArguments(uid: uid_t = getuid()) -> [String] {
        ["-a", "-d", "cwd", "-u", String(uid), "-n", "-P", "+c", "0", "-F", "pcn"]
    }

    static func processWorkplaces(roots: Roots, runner: any CommandRunning,
                                  timeout: Duration) async -> [WorkSignals.Workplace] {
        // ponytail: the lsof process may outlive the timeout; its late output is dropped, not awaited.
        let output: String? = await withTimeout(timeout) {
            guard let result = try? await runner.run(lsof, lsofArguments()), result.succeeded else { return nil }
            return result.stdout
        }
        guard let output else { return [] }
        return workplaces(fromLsof: output, roots: roots)
    }

    /// One workplace per folder people work in (`ProjectAreas`); the first process seen names the reason.
    public static func workplaces(fromLsof output: String, roots: Roots) -> [WorkSignals.Workplace] {
        let areas = ProjectAreas(roots: roots)
        var command = ""
        var seen: Set<String> = []
        var places: [WorkSignals.Workplace] = []
        for line in output.split(separator: "\n", omittingEmptySubsequences: true) {
            guard let tag = line.first else { continue }
            let value = String(line.dropFirst())
            switch tag {
            case "c": command = value
            case "n":
                guard let original = areas.workplacePath(value) else { continue }
                let path = developerTool(command).map { areas.enclosingProject(of: original, tool: $0) } ?? original
                guard seen.insert(path.lowercased()).inserted else { continue }
                places.append(WorkSignals.Workplace(path: path, reason: processReason(command)))
            default: break
            }
        }
        return places
    }

    static let shells: Set<String> = ["zsh", "bash", "fish", "sh", "nu", "tcsh", "csh", "ksh", "dash", "login"]
    /// Command-name prefixes (lower-case) of editors and coding agents, and how to name them.
    static let editorProcesses: [(prefix: String, app: String)] = [
        ("cursor", "Cursor"), ("code helper", "VS Code"), ("code -", "VS Code"), ("windsurf", "Windsurf"),
        ("xcode", "Xcode"), ("zed", "Zed"), ("sublime", "Sublime Text"), ("nova", "Nova"), ("nvim", "Neovim"),
        ("idea", "JetBrains"), ("pycharm", "PyCharm"), ("webstorm", "WebStorm"), ("goland", "GoLand"),
        ("rustrover", "RustRover"), ("android studio", "Android Studio"), ("studio ", "Android Studio"),
        ("docker", "Docker"), ("podman", "Podman"),
        ("vim", "Vim"), ("emacs", "Emacs"), ("claude", "Claude Code"), ("codex", "Codex"), ("aider", "Aider"),
    ]

    /// "A terminal is open in it", "Open in Cursor", "node is running in it".
    static func processReason(_ command: String) -> String {
        let name = command.lowercased()
        if shells.contains(name) { return "A terminal is open in it" }
        if let tool = developerTool(command) {
            let builders: Set<String> = ["Flutter", "Dart", "Gradle", "Cargo", "Rust", "rust-analyzer", "Docker", "Podman",
                                         "Android Debug Bridge", "Android Emulator"]
            return builders.contains(tool) ? "\(tool) is running in it" : "Open in \(tool)"
        }
        if let editor = editorProcesses.first(where: { name.hasPrefix($0.prefix) }) { return "Open in \(editor.app)" }
        return "\(command) is running in it"
    }

    // MARK: Editors

    /// Folders opened in VS Code, Cursor, Windsurf or Xcode within `recentWindow`, newest first.
    public static func editorWorkplaces(roots: Roots, now: Date) -> [WorkSignals.Workplace] {
        let areas = ProjectAreas(roots: roots)
        var found: [(place: WorkSignals.Workplace, used: Date)] = []
        found.append(contentsOf: jetBrainsWorkplaces(roots: roots, now: now, areas: areas).map { ($0.place, $0.used) })
        for (folder, app) in codeFamily {
            let storage = roots.home("Library/Application Support/\(folder)/User/workspaceStorage")
            guard case .success(let entries) = DirectoryListing.list(storage) else { continue }
            for entry in entries where entry.isDirectory && !entry.isSymlink {
                guard let folderPath = codeWorkspaceFolder(entry.url.appendingPathComponent("workspace.json")) else { continue }
                let state = entry.url.appendingPathComponent("state.vscdb")
                let used = max(entry.modified, modificationDate(state) ?? .distantPast)
                guard now.timeIntervalSince(used) <= recentWindow, let path = areas.workplacePath(folderPath) else { continue }
                found.append((WorkSignals.Workplace(path: path, reason: "Opened in \(app) \(ago(used, now: now))"), used))
            }
        }
        let derived = roots.home("Library/Developer/Xcode/DerivedData")
        if case .success(let entries) = DirectoryListing.list(derived) {
            for entry in entries where entry.isDirectory && !entry.isSymlink {
                guard let plist = CleanupSources.readPlist(entry.url.appendingPathComponent("info.plist")),
                      let workspace = plist["WorkspacePath"] as? String, workspace.hasPrefix("/") else { continue }
                let used = plist["LastAccessedDate"] as? Date ?? entry.modified
                guard now.timeIntervalSince(used) <= recentWindow,
                      let path = areas.workplacePath(xcodeProjectFolder(workspace)) else { continue }
                found.append((WorkSignals.Workplace(path: path, reason: "Opened in Xcode \(ago(used, now: now))"), used))
            }
        }
        var seen: Set<String> = []
        return found.sorted { $0.used > $1.used }.map(\.place).filter { seen.insert($0.path.lowercased()).inserted }
    }

    static let codeFamily: [(folder: String, app: String)] = [
        ("Code", "VS Code"), ("Code - Insiders", "VS Code"), ("Cursor", "Cursor"), ("Windsurf", "Windsurf"),
        ("VSCodium", "VSCodium"), ("Zed", "Zed"),
    ]

    /// `{"folder":"file:///…"}` is the folder; `{"workspace":"file:///…/x.code-workspace"}` means its folder.
    static func codeWorkspaceFolder(_ json: URL) -> String? {
        guard let data = try? Data(contentsOf: json),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if let folder = object["folder"] as? String, let url = URL(string: folder), url.isFileURL { return url.path }
        if let workspace = object["workspace"] as? String, let url = URL(string: workspace), url.isFileURL {
            return url.deletingLastPathComponent().path
        }
        return nil
    }

    /// "…/App.xcodeproj" and "…/App.xcworkspace" are inside the project folder; a package folder is the project.
    static func xcodeProjectFolder(_ workspace: String) -> String {
        let ext = (workspace as NSString).pathExtension.lowercased()
        return ["xcodeproj", "xcworkspace"].contains(ext) ? (workspace as NSString).deletingLastPathComponent : workspace
    }

    static func modificationDate(_ url: URL) -> Date? {
        try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }

    /// "today", "yesterday", "3 days ago".
    static func ago(_ date: Date, now: Date) -> String {
        let days = Int(max(0, now.timeIntervalSince(date)) / 86_400)
        switch days {
        case 0: return "today"
        case 1: return "yesterday"
        default: return "\(days) days ago"
        }
    }

    // MARK: Hold-back

    /// Items in a workplace right now, with the reason for the summary (the shape of `OpenOwners.heldBack`).
    public static func heldBack(_ items: [ScanItem], signals: WorkSignals) -> [(item: ScanItem, reason: String)] {
        guard !signals.isEmpty else { return [] }
        return items.compactMap { item in
            signals.activity(for: item).map { (item, heldBackReason($0)) }
        }
    }

    public static func heldBackReason(_ activity: String) -> String {
        "\(activity), so this was left in place. Close it and try again."
    }

    /// Scan time, as the item's detail: "Open in Cursor · not ticked".
    public static func note(_ activity: String) -> String { "\(activity) · not ticked" }
}

/// Which working directories are places people work in. Inside the home folder: at least two levels down and not in
/// Library (`~/Developer/app`, `~/Documents/ChatGPT/pwa`; not `~`, `~/Developer`, `~/Library/Containers/…`). Outside
/// it: a folder on another volume, or in Users/Shared. Nothing else (system folders, `/`, `/private/tmp`).
// ponytail: two levels down is a heuristic for "a project, not an area"; a shell idling in ~/Developer protects nothing.
struct ProjectAreas {
    let home: String
    let volumes: String
    let shared: String

    init(roots: Roots) {
        let resolve = { (url: URL) in PathUtils.resolvePartially(PathUtils.normalize(url.path)) }
        home = resolve(roots.home)
        volumes = resolve(roots.path("/Volumes"))
        shared = resolve(roots.path("/Users/Shared"))
    }

    func workplacePath(_ raw: String) -> String? {
        guard raw.hasPrefix("/"), !raw.hasSuffix(" (deleted)") else { return nil }
        let path = PathUtils.resolvePartially(PathUtils.normalize(raw))
        if PathUtils.isStrictlyInside(path, home, caseInsensitive: true) {
            let relative = components(of: path, below: home)
            guard relative[0].caseInsensitiveCompare("Library") != .orderedSame else { return nil }
            if relative.count == 1 {
                // A project kept directly in the home folder, such as ~/my-flutter-app.
                return Self.developerMarkers.contains { FileManager.default.fileExists(atPath: PathUtils.join(path, $0)) }
                    ? path : nil
            }
            return path
        }
        if PathUtils.isStrictlyInside(path, volumes, caseInsensitive: true) {
            return components(of: path, below: volumes).count >= 2 ? path : nil
        }
        if PathUtils.isStrictlyInside(path, shared, caseInsensitive: true) { return path }
        return nil
    }

    static let developerMarkers = ["pubspec.yaml", "Cargo.toml", "build.gradle", "build.gradle.kts",
                                   "settings.gradle", "settings.gradle.kts", ".idea", "Dockerfile",
                                   "compose.yaml", "compose.yml", "docker-compose.yml", "docker-compose.yaml"]

    /// Developer tools often run in a subfolder: Flutter in android/, Cargo in a workspace crate, Docker in a service.
    func enclosingProject(of path: String, tool: String) -> String {
        let markers: [String]
        switch tool {
        case "Flutter", "Dart": markers = ["pubspec.yaml"]
        case "Cargo", "Rust", "rust-analyzer": markers = ["Cargo.toml"]
        case "Android Studio", "Gradle", "Android Debug Bridge", "Android Emulator":
            markers = ["settings.gradle", "settings.gradle.kts", "pubspec.yaml", "build.gradle", "build.gradle.kts"]
        case "Docker", "Podman":
            markers = ["compose.yaml", "compose.yml", "docker-compose.yml", "docker-compose.yaml", "Dockerfile"]
        default: markers = [".idea", "Cargo.toml", "pubspec.yaml", "settings.gradle", "settings.gradle.kts"]
        }
        var current = path
        var found: String?
        while workplacePath(current) != nil {
            let has = { (marker: String) in PathUtils.lstatError(PathUtils.join(current, marker)) == 0 }
            if markers.contains(where: has) {
                if found == nil {
                    found = current
                } else if tool == "Flutter" || tool == "Dart" {
                    // Flutter's platform folders can sit below the Dart package.
                    if has("pubspec.yaml") && (has(".dart_tool") || has("lib")) { found = current }
                } else if ["Cargo", "Rust", "rust-analyzer"].contains(tool) {
                    if let data = DeveloperMetadata.read(PathUtils.join(current, "Cargo.toml")),
                       let text = String(data: data, encoding: .utf8), text.contains("[workspace]") {
                        found = current
                    }
                } else if ["Android Studio", "Gradle", "Android Debug Bridge", "Android Emulator"].contains(tool) {
                    if has("settings.gradle") || has("settings.gradle.kts") || has("pubspec.yaml") { found = current }
                }
            }
            // A repository boundary separates unrelated nested projects, unless the tool's own project continues above.
            if found != nil, has(".git") { break }
            let parent = (current as NSString).deletingLastPathComponent
            if parent == current { break }
            current = parent
        }
        return found ?? path
    }

    private func components(of path: String, below ancestor: String) -> [String] {
        path.dropFirst(ancestor.count).split(separator: "/").map(String.init)
    }
}
