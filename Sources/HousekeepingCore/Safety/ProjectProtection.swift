import Darwin
import Foundation

/// Content that must survive developer cleanup: folders marked to keep, and Git repositories inside build artefacts.
enum ProjectProtection {
    static let keepMarkers: Set<String> = [".housekeeper-keep", "do_not_delete", "do-not-delete"]
    static let keepReason = "Contains or is inside a folder marked to keep"
    static let gitReason = "Contains a Git repository"
    static let gitMetadataReason = "Git repository metadata"

    static func isKeepMarker(_ name: String) -> Bool {
        switch name.utf8.count {
        case 13, 15, 17: return keepMarkers.contains(name.lowercased())
        default: return false
        }
    }

    /// Cheap pre-check for the file walker: most entries are neither a marker nor Git metadata.
    static func classify(_ entry: BulkEntry, includeGit: Bool) -> String? {
        guard let pointer = entry.namePointer else { return nil }
        let length = entry.nameLength
        guard length == 4 || length == 13 || length == 15 || length == 17 else { return nil }
        let first = pointer.load(as: UInt8.self)
        guard first == 0x2E || first == 0x44 || first == 0x64 else { return nil }
        let name = entry.name
        if isKeepMarker(name) { return keepReason }
        if includeGit && name.lowercased() == ".git" { return gitReason }
        return nil
    }

    static func exists(_ path: String) -> Bool {
        var info = stat()
        if lstat(path, &info) == 0 { return true }
        return errno != ENOENT && errno != ENOTDIR
    }

    static func hasMarker(in folder: String) -> Bool {
        for marker in [".housekeeper-keep", "DO_NOT_DELETE", "DO-NOT-DELETE"] {
            if exists(PathUtils.join(folder, marker)) { return true }
        }
        return ProtectionDirectoryCache.shared.read(folder).keepMarker
    }

    /// A marker in the item's folder or an enclosing folder protects everything below it.
    static func ancestorMarker(for path: String, roots: Roots, memo: ProtectionScanMemo? = nil) -> String? {
        // The item itself is checked by the descendant walk; here check its enclosing folders.
        let start = (PathUtils.normalize(path) as NSString).deletingLastPathComponent
        guard let memo else { return marker(from: start, roots: roots, memo: nil) }
        if let known = memo.markers[start] { return known }
        let reason = marker(from: start, roots: roots, memo: memo)
        memo.markers[start] = .some(reason)
        return reason
    }

    private static func marker(from start: String, roots: Roots, memo: ProtectionScanMemo?) -> String? {
        let home = resolve(roots.home.path, memo)
        let boundary = roots.isOverridden ? resolve(roots.root.path, memo) : "/"
        var folder = start
        while folder.count > 1, PathUtils.isInside(folder, boundary, caseInsensitive: true) {
            if hasMarker(in: folder) { return keepReason }
            if folder.caseInsensitiveCompare(home) == .orderedSame || folder == boundary { break }
            folder = (folder as NSString).deletingLastPathComponent
        }
        return nil
    }

    private static func resolve(_ path: String, _ memo: ProtectionScanMemo?) -> String {
        memo?.resolve(path) ?? PathUtils.resolvePartially(path)
    }

    static let dependencyNames: Set<String> = Set(CleanupSources.dependencyKinds.map { $0.folder.lowercased() })

    /// Build artefacts and dependency folders, whose enclosing project may have its own Git repository.
    static func isDeveloperArtefact(_ path: String, roots: Roots, memo: ProtectionScanMemo? = nil) -> Bool {
        let normalized = PathUtils.normalize(path)
        for relative in ["Library/Developer/Xcode/DerivedData", "Library/Developer/XcodeBuildMCP/workspaces"] {
            let logical = roots.home(relative).path
            if PathUtils.isStrictlyInside(normalized, logical, caseInsensitive: true) { return true }
            let resolved = resolve(logical, memo)
            if resolved != logical && PathUtils.isStrictlyInside(normalized, resolved, caseInsensitive: true) { return true }
        }
        let name = (normalized as NSString).lastPathComponent.lowercased()
        guard dependencyNames.contains(name) || name == "deriveddata" else { return false }
        let parent = (normalized as NSString).deletingLastPathComponent
        return isProjectFolder(parent) || name == "deriveddata"
    }

    /// An artefact or anything inside one, so selecting a descendant cannot bypass Git protection.
    static func isWithinDeveloperArtefact(_ path: String, roots: Roots, memo: ProtectionScanMemo? = nil) -> Bool {
        if isDeveloperArtefact(path, roots: roots, memo: memo) { return true }
        let start = (PathUtils.normalize(path) as NSString).deletingLastPathComponent
        guard let memo else { return hasArtefactAncestor(from: start, roots: roots, memo: nil) }
        if let known = memo.artefacts[start] { return known }
        let inside = hasArtefactAncestor(from: start, roots: roots, memo: memo)
        memo.artefacts[start] = inside
        return inside
    }

    private static func hasArtefactAncestor(from start: String, roots: Roots, memo: ProtectionScanMemo?) -> Bool {
        let home = resolve(roots.home.path, memo)
        let logicalHome = PathUtils.normalize(roots.home.path)
        let boundary = roots.isOverridden ? resolve(roots.root.path, memo) : "/"
        let logicalBoundary = roots.isOverridden ? PathUtils.normalize(roots.root.path) : "/"
        var folder = start
        while folder.count > 1 {
            if [home, logicalHome, boundary, logicalBoundary].contains(where: {
                $0.caseInsensitiveCompare(folder) == .orderedSame
            }) { break }
            let name = (folder as NSString).lastPathComponent.lowercased()
            if dependencyNames.contains(name) || name == "deriveddata" {
                let parent = (folder as NSString).deletingLastPathComponent
                if name == "deriveddata" { return true }
                if parent.caseInsensitiveCompare(home) != .orderedSame,
                   parent.caseInsensitiveCompare(logicalHome) != .orderedSame,
                   isProjectFolder(parent) { return true }
            }
            folder = (folder as NSString).deletingLastPathComponent
        }
        return false
    }

    static let projectMarkers = [".git", "package.json", "Cargo.toml", "pubspec.yaml", "Package.swift",
                                 "build.gradle", "build.gradle.kts", "settings.gradle", "settings.gradle.kts",
                                 "pyproject.toml", "requirements.txt", "go.mod", "pom.xml", "Podfile",
                                 "composer.json", "Gemfile", "mix.exs", "CMakeLists.txt", "project.pbxproj",
                                 ".idea", "Dockerfile", "compose.yaml", "compose.yml",
                                 "docker-compose.yml", "docker-compose.yaml"]

    static func isProjectFolder(_ folder: String) -> Bool {
        if projectMarkers.contains(where: { marker in
            PathUtils.lstatError(PathUtils.join(folder, marker)) == 0
        }) { return true }
        return ProtectionDirectoryCache.shared.read(folder).projectBundle
    }

    /// Nearest enclosing project, without leaving the home folder or a fixture.
    static func enclosingProject(of path: String, roots: Roots, includeSelf: Bool = false) -> String? {
        let home = PathUtils.resolvePartially(roots.home.path)
        let boundary = roots.isOverridden ? PathUtils.resolvePartially(roots.root.path) : "/"
        var folder = includeSelf ? PathUtils.normalize(path) : (PathUtils.normalize(path) as NSString).deletingLastPathComponent
        while folder.count > 1, PathUtils.isStrictlyInside(folder, boundary, caseInsensitive: true) || (!roots.isOverridden && folder != "/") {
            if folder.caseInsensitiveCompare(home) == .orderedSame { return nil }
            if isProjectFolder(folder) { return folder }
            let parent = (folder as NSString).deletingLastPathComponent
            if parent == folder { break }
            folder = parent
        }
        return nil
    }

    static func isInsideGit(_ path: String) -> Bool {
        path.split(separator: "/").contains { $0.lowercased() == ".git" }
    }

    /// Xcode records the project in DerivedData's info.plist.
    static func associatedProject(of path: String, roots: Roots, memo: ProtectionScanMemo? = nil) -> String? {
        for relative in ["Library/Developer/Xcode/DerivedData"] {
            let root = resolve(roots.home(relative).path, memo)
            let logical = PathUtils.normalize(roots.home(relative).path)
            let base = PathUtils.isStrictlyInside(path, root, caseInsensitive: true) ? root
                : (PathUtils.isStrictlyInside(path, logical, caseInsensitive: true) ? logical : nil)
            guard let base else { continue }
            guard let child = path.dropFirst(base.count).split(separator: "/").first else { continue }
            let folder = PathUtils.join(base, String(child))
            if let plist = BoundedPlist.read(PathUtils.join(folder, "info.plist")),
               let workspace = plist["WorkspacePath"] as? String, workspace.hasPrefix("/") {
                return PathUtils.resolvePartially(WorkInProgress.xcodeProjectFolder(workspace))
            }
        }
        return nil
    }

    /// Checks that don't need to walk the item.
    static func directReason(for path: String, roots: Roots, project: String? = nil,
                             memo: ProtectionScanMemo? = nil) -> String? {
        let name = (path as NSString).lastPathComponent
        if isKeepMarker(name) { return keepReason }
        if let reason = ancestorMarker(for: path, roots: roots, memo: memo) { return reason }
        if let linked = project.map({ PathUtils.resolvePartially(WorkInProgress.xcodeProjectFolder($0)) })
            ?? associatedProject(of: path, roots: roots, memo: memo) {
            if hasMarker(in: linked) { return keepReason }
            if let reason = ancestorMarker(for: linked, roots: roots, memo: memo) { return reason }
        }
        return nil
    }
}

/// Answers shared by the items of one scan batch: thousands of caches have the same enclosing folders. Only for
/// deciding what a scan lists. A move never passes one, so it checks the disk as it is at that moment.
final class ProtectionScanMemo {
    fileprivate var markers: [String: String?] = [:]
    fileprivate var artefacts: [String: Bool] = [:]
    private var resolved: [String: String] = [:]
    private var user: ProtectedLocationsCache.State?

    func resolve(_ path: String) -> String {
        if let known = resolved[path] { return known }
        let value = PathUtils.resolvePartially(path)
        resolved[path] = value
        return value
    }

    func userLocations(roots: Roots) -> ProtectedLocationsCache.State {
        if let user { return user }
        let state = ProtectedLocationsCache.shared.read(roots: roots)
        user = state
        return state
    }
}

/// Reads the user's cross-module protected locations without changing a damaged settings file.
final class ProtectedLocationsCache: @unchecked Sendable {
    static let shared = ProtectedLocationsCache()

    struct State: Sendable {
        var paths: [String] = []
        var unreadable = false
        var exclusions: [IgnoreRule] = []
    }

    private struct Entry {
        let signature: String
        let state: State
    }

    private let lock = NSLock()
    private var entries: [String: Entry] = [:]
    private var unsaved: [String: State] = [:]

    private static func makeState(paths raw: [String], exclusions: [IgnoreRule]) -> State {
        var paths: [String] = []
        for path in raw where path.hasPrefix("/") {
            let normalized = PathUtils.normalize(path)
            paths.append(normalized)
            let resolved = PathUtils.resolvePartially(normalized)
            if resolved != normalized { paths.append(resolved) }
        }
        return State(paths: paths, exclusions: exclusions)
    }

    /// Keeps protection chosen in this session effective even when saving the settings fails.
    func setUnsaved(_ settings: AppSettings?, for file: String) {
        lock.withLock {
            if let settings {
                unsaved[file] = Self.makeState(paths: settings.protectedLocations, exclusions: settings.ignoreRules)
            } else {
                unsaved.removeValue(forKey: file)
            }
        }
    }

    func read(roots: Roots) -> State {
        let file = roots.appData.appendingPathComponent("settings.json").path
        var state = readDisk(roots: roots)
        if let extra = lock.withLock({ unsaved[file] }) {
            state.paths += extra.paths.filter { !state.paths.contains($0) }
            state.exclusions += extra.exclusions.filter { !state.exclusions.contains($0) }
        }
        return state
    }

    private func readDisk(roots: Roots) -> State {
        let file = roots.appData.appendingPathComponent("settings.json").path
        var info = stat()
        if lstat(file, &info) != 0 {
            return errno == ENOENT || errno == ENOTDIR ? State() : State(unreadable: true)
        }
        let signature = "\(info.st_dev):\(info.st_ino):\(info.st_size):\(info.st_mtimespec.tv_sec):\(info.st_mtimespec.tv_nsec):\(info.st_ctimespec.tv_sec):\(info.st_ctimespec.tv_nsec)"
        return lock.withLock {
            if let entry = entries[file], entry.signature == signature { return entry.state }
            var state = State()
            if let data = DeveloperMetadata.read(file, limit: 8 << 20),
               let stored = try? JSONFile.decoder.decode(AppSettings.self, from: data) {
                state = Self.makeState(paths: stored.protectedLocations, exclusions: stored.ignoreRules)
            } else {
                state.unreadable = true
            }
            if entries.count > 64 { entries.removeAll() }
            entries[file] = Entry(signature: signature, state: state)
            return state
        }
    }
}

/// Bounded reads of developer tools' metadata. Links, special files and oversized files are ignored.
enum DeveloperMetadata {
    static func read(_ path: String, limit: Int = 1 << 20) -> Data? {
        let fd = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG, info.st_size <= limit else { return nil }
        if info.st_size == 0 { return Data() }
        return try? handle.read(upToCount: limit)
    }

    static func json(_ url: URL) -> [String: Any]? {
        guard let data = read(url.path) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    static func modified(_ path: String) -> Date? {
        var info = stat()
        guard lstat(path, &info) == 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(info.st_mtimespec.tv_sec))
    }
}

extension TrashService {
    /// Exclusions added after a scan still prevent removal.
    func exclusionBlock(for url: URL, module: ModuleID) -> TrashBlock? {
        let roots = pathGuard.roots
        let rules = ProtectedLocationsCache.shared.read(roots: roots).exclusions
        guard !rules.isEmpty else { return nil }
        let logical = PathUtils.normalize(url.path)
        let location = PathUtils.location(logical) ?? logical
        let linked = ProjectProtection.associatedProject(of: location, roots: roots)
        var modules: Set<ModuleID> = [module]
        if module == .smartCare { modules.formUnion([.cleanup, .myClutter, .applications]) }
        for rule in rules where modules.contains(rule.module) {
            let excluded: String
            switch rule.target {
            case .pathPrefix(let path): excluded = path
            case .itemID(let id):
                guard id.hasPrefix("/") else { continue }
                excluded = id
            }
            let normalized = PathUtils.normalize(excluded)
            let resolved = PathUtils.resolvePartially(normalized)
            for candidate in [logical, location] {
                for path in Set([normalized, resolved]) {
                    if PathUtils.isInside(candidate, path, caseInsensitive: true)
                        || PathUtils.isInside(path, candidate, caseInsensitive: true) {
                        return .guarded("Excluded in Settings: \(excluded). Remove the exclusion before moving this item.")
                    }
                }
            }
            if let linked, PathUtils.isInside(linked, resolved, caseInsensitive: true) {
                return .guarded("This build data belongs to a project excluded in Settings: \(excluded).")
            }
        }
        return nil
    }
}
