import Darwin
import Foundation
import ObjectiveC
import Testing
@testable import HousekeepingCore

/// Shared support for the Phase 7 suites. Every fixture is a unique temporary tree addressed as an HK_ROOT.
final class SafetyFixture: @unchecked Sendable {
    let fx: Fixture
    let roots: Roots
    let service: TrashService

    init() throws {
        let fx = try Fixture()
        self.fx = fx
        roots = Roots.fromEnvironment(["HK_ROOT": fx.root.path])
        precondition(roots.isOverridden && roots == fx.roots)
        try fx.dir("~")
        try FileManager.default.createDirectory(at: fx.roots.appData, withIntermediateDirectories: true)
        try FixtureTrashRedirect.register(fx.root.path, trash: fx.dir("/SafetyTrash").path)
        service = TrashService(
            pathGuard: PathGuardTests.makeGuard(fx),
            ledger: TrashLedger(fileURL: fx.roots.appData.appendingPathComponent("trash-ledger.json")))
    }

    deinit {
        fx.remove()
    }

    var trash: URL { fx.resolve("/SafetyTrash") }

    func scanner(ignore: [IgnoreRule] = [], options: CleanupOptions = CleanupOptions(),
                 only: [CategoryInfo]? = nil) -> CleanupScanner {
        let skipping = only.map { selected in
            Set(CleanupCatalog.all.map(\.id)).subtracting(selected.map(\.id))
        } ?? []
        return CleanupScanner(roots: roots, ignore: ignore, pathGuard: service.pathGuard,
                              options: options, skipping: skipping)
    }

    /// Content, link target and identity of every entry, without following symbolic links.
    /// Housekeeper's own ledger and the fixture's Bin are left out.
    func snapshot(under start: URL? = nil) throws -> [String: String] {
        var result: [String: String] = [:]
        let excluded = [roots.appData.appendingPathComponent("trash-ledger.json").path, trash.path]
        func visit(_ path: String) throws {
            if excluded.contains(path) { return }
            var info = stat()
            guard lstat(path, &info) == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
            switch info.st_mode & S_IFMT {
            case S_IFLNK:
                let target = try FileManager.default.destinationOfSymbolicLink(atPath: path)
                result[path] = "link:\(target)"
            case S_IFDIR:
                result[path] = "dir:\(info.st_ino)"
                for name in try FileManager.default.contentsOfDirectory(atPath: path) {
                    try visit(path + "/" + name)
                }
            case S_IFREG:
                let data = try Data(contentsOf: URL(fileURLWithPath: path))
                result[path] = "file:\(info.st_ino):\(data.base64EncodedString())"
            default:
                result[path] = "other:\(info.st_mode & S_IFMT)"
            }
        }
        try visit((start ?? fx.root).path)
        return result
    }

    func replace(_ url: URL, withLinkTo destination: String, aside: String = "/saved") throws {
        let saved = fx.resolve(aside)
        try FileManager.default.moveItem(at: url, to: saved)
        try FileManager.default.createSymbolicLink(atPath: url.path, withDestinationPath: destination)
    }

    static func request(_ item: ScanItem, cached: Bool = false) -> TrashRequest {
        TrashRequest(url: item.url, allowedRoot: item.allowedRoot,
                     knownBytes: cached ? item.allocatedSize : nil,
                     measuredAt: cached ? Date() : nil)
    }
}

/// Redirects the final Trash move for every fixture into that fixture's own Bin, so no test puts anything in
/// the user's. `Fixture` registers its root with a Bin beside it; `SafetyFixture` keeps the Bin inside.
/// All validation, measuring, ledger writes and Undo still run through the real TrashService.
enum FixtureTrashRedirect {
    private typealias Implementation = @convention(c) (
        AnyObject, Selector,
        NSURL,
        AutoreleasingUnsafeMutablePointer<NSURL?>?,
        AutoreleasingUnsafeMutablePointer<NSError?>?
    ) -> Bool

    private static let lock = NSLock()
    nonisolated(unsafe) private static var bins: [String: String] = [:]
    nonisolated(unsafe) private static var original: Implementation?

    private static let installed: Bool = {
        let selector = NSSelectorFromString("trashItemAtURL:resultingItemURL:error:")
        guard let method = class_getInstanceMethod(FileManager.self, selector) else { return false }
        let previous = unsafeBitCast(method_getImplementation(method), to: Implementation.self)
        original = previous
        let block: @convention(block) (
            AnyObject, NSURL,
            AutoreleasingUnsafeMutablePointer<NSURL?>?,
            AutoreleasingUnsafeMutablePointer<NSError?>?
        ) -> Bool = { manager, url, resulting, error in
            let path = url.path ?? ""
            let match = lock.withLock {
                bins.first { path == $0.key || path.hasPrefix($0.key + "/") }
            }
            guard let (root, bin) = match else { return previous(manager, selector, url, resulting, error) }
            do {
                let source = URL(fileURLWithPath: path)
                let parent = PathUtils.realPath(source.deletingLastPathComponent().path) ?? ""
                guard PathUtils.isInside(parent, root) else { throw POSIXError(.EPERM) }
                let destination = URL(fileURLWithPath: bin)
                    .appendingPathComponent(UUID().uuidString + "-" + source.lastPathComponent)
                try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(),
                                                        withIntermediateDirectories: true)
                try FileManager.default.moveItem(at: source, to: destination)
                resulting?.pointee = destination as NSURL
                return true
            } catch let failure {
                error?.pointee = failure as NSError
                return false
            }
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
        return true
    }()

    static func register(_ root: String, trash: String) throws {
        try #require(installed, "Could not redirect Trash moves into the fixture")
        lock.withLock { bins[root] = trash }
    }

    static func unregister(_ root: String) {
        lock.withLock { _ = bins.removeValue(forKey: root) }
    }
}
